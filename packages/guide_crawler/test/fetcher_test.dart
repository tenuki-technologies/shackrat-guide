import 'dart:async';
import 'dart:io';

import 'package:guide_crawler/guide_crawler.dart';
import 'package:test/test.dart';

/// A site on the loopback, for the fetcher to read, that remembers what it
/// was asked and when.
class _Site {
  _Site._(this.server) {
    server.listen(_handle);
  }

  static Future<_Site> start() async =>
      _Site._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer server;
  final log = <({String path, DateTime at, String? agent})>[];

  /// What robots.txt answers; null is a 404.
  String? robots;
  int robotsStatus = 200;

  /// Where robots.txt redirects to, if it does.
  String? robotsRedirect;

  /// How many times robots.txt's connection is cut before it answers.
  int robotsDrops = 0;

  /// Path -> what it does.
  final pages = <String, void Function(HttpResponse)>{};

  String get origin => 'http://127.0.0.1:${server.port}';
  Uri url(String path) => Uri.parse('$origin$path');

  List<String> get paths => [for (final r in log) r.path];

  void _handle(HttpRequest request) {
    final path = request.uri.hasQuery
        ? '${request.uri.path}?${request.uri.query}'
        : request.uri.path;
    log.add((
      path: path,
      at: DateTime.now(),
      agent: request.headers.value(HttpHeaders.userAgentHeader),
    ));
    final response = request.response;
    if (request.uri.path == '/robots.txt') {
      if (robotsDrops > 0) {
        robotsDrops--;
        response.detachSocket(writeHeaders: false).then((s) => s.destroy());
        return;
      }
      if (robotsRedirect != null) {
        response.statusCode = 302;
        response.headers.set(HttpHeaders.locationHeader, robotsRedirect!);
        response.close();
        return;
      }
      response.statusCode = robotsStatus;
      if (robots != null) {
        response.headers.contentType = ContentType.text;
        response.write(robots);
      }
      response.close();
      return;
    }
    final page = pages[request.uri.path];
    if (page == null) {
      response.statusCode = 404;
      response.close();
      return;
    }
    page(response);
  }

  static void html(HttpResponse r, [String body = '<p>hi</p>']) {
    r.headers.contentType = ContentType.html;
    r.write(body);
    r.close();
  }

  Future<void> close() => server.close(force: true);
}

Fetcher _fetcher({
  SourcePolicy policy = const SourcePolicy(blocked: []),
  Duration minDelay = Duration.zero,
  int maxBytes = 1024 * 1024,
}) => Fetcher(
  policy: policy,
  minDelay: minDelay,
  maxBytes: maxBytes,
  retryAfter: const Duration(milliseconds: 50),
);

void main() {
  late _Site site;
  late Fetcher fetcher;

  setUp(() async {
    site = await _Site.start();
    site.pages['/ok'] = _Site.html;
    fetcher = _fetcher();
  });
  tearDown(() async {
    fetcher.close();
    await site.close();
  });

  group('reading a page', () {
    test('gets it, saying who we are, and robots.txt first', () async {
      final result = await fetcher.get(site.url('/ok'));
      expect(result, isA<Fetched>());
      final page = result as Fetched;
      expect(page.status, 200);
      expect(page.body, '<p>hi</p>');
      expect(page.url, site.url('/ok'));
      expect(site.paths, ['/robots.txt', '/ok']);
      expect(site.log.last.agent, startsWith('ShackRatGuide/'));
    });

    test('reads a site\'s robots.txt once, however many pages', () async {
      site.pages['/two'] = _Site.html;
      await fetcher.get(site.url('/ok'));
      await fetcher.get(site.url('/two'));
      expect(site.paths, ['/robots.txt', '/ok', '/two']);
    });

    test('says why when there is no page', () async {
      final result = await fetcher.get(site.url('/missing'));
      expect(result, isA<NotFetched>());
      expect((result as NotFetched).reason, SkipReason.status);
      expect(result.detail, contains('404'));
    });

    test('reads only web pages, and says what it was given instead', () async {
      site.pages['/data.csv'] = (r) {
        r.headers.contentType = ContentType('text', 'csv');
        r.write('a,b');
        r.close();
      };
      final result = await fetcher.get(site.url('/data.csv'));
      expect((result as NotFetched).reason, SkipReason.contentType);
      expect(result.detail, contains('csv'));
    });

    test('refuses a page that is too long, and stops reading it', () async {
      site.pages['/big'] = (r) => _Site.html(r, 'x' * 5000);
      final small = _fetcher(maxBytes: 1000);
      addTearDown(small.close);
      final result = await small.get(site.url('/big'));
      expect((result as NotFetched).reason, SkipReason.tooLarge);
    });

    test('says so when nothing answers', () async {
      final dead = await _Site.start();
      final url = dead.url('/ok');
      await dead.close();
      final result = await fetcher.get(url);
      expect(result, isA<NotFetched>());
      expect(
        (result as NotFetched).reason,
        SkipReason.robots,
        reason: 'no answer for robots.txt means no, before the page is tried',
      );
    });

    test('leaves the fragment off what it asks for', () async {
      await fetcher.get(site.url('/ok#section'));
      expect(site.paths, ['/robots.txt', '/ok']);
    });
  });

  group('robots.txt', () {
    test('is obeyed: a disallowed path is not asked for', () async {
      site.robots = 'User-agent: *\nDisallow: /private/\n';
      site.pages['/private/x'] = _Site.html;
      final result = await fetcher.get(site.url('/private/x'));
      expect((result as NotFetched).reason, SkipReason.robots);
      expect(site.paths, ['/robots.txt']);
    });

    test('is obeyed for a group naming us, over *', () async {
      site.robots =
          'User-agent: *\nDisallow:\nUser-agent: ShackRatGuide\nDisallow: /ok\n';
      final result = await fetcher.get(site.url('/ok'));
      expect((result as NotFetched).reason, SkipReason.robots);
      expect(site.paths, ['/robots.txt']);
    });

    test('is obeyed with a query string in the path', () async {
      site.robots = 'User-agent: *\nDisallow: /ok?\n';
      final result = await fetcher.get(site.url('/ok?id=1'));
      expect((result as NotFetched).reason, SkipReason.robots);
      expect(await fetcher.get(site.url('/ok')), isA<Fetched>());
    });

    test('allows everything where there is none (a 404)', () async {
      site.robots = null;
      site.robotsStatus = 404;
      expect(await fetcher.get(site.url('/ok')), isA<Fetched>());
    });

    test(
      'refuses everything where it can\'t be had (a server error)',
      () async {
        site.robotsStatus = 503;
        site.robots = 'User-agent: *\nDisallow:\n';
        final result = await fetcher.get(site.url('/ok'));
        expect((result as NotFetched).reason, SkipReason.robots);
        expect(site.paths, [
          '/robots.txt',
        ], reason: 'the page is never asked for');
      },
    );

    test(
      'is asked of a redirect\'s target, not just the first address',
      () async {
        site.robots = 'User-agent: *\nDisallow: /secret\n';
        site.pages['/go'] = (r) {
          r.statusCode = 302;
          r.headers.set(HttpHeaders.locationHeader, '/secret');
          r.close();
        };
        site.pages['/secret'] = _Site.html;
        final result = await fetcher.get(site.url('/go'));
        expect((result as NotFetched).reason, SkipReason.robots);
        expect(result.url.path, '/secret');
        expect(site.paths, [
          '/robots.txt',
          '/go',
        ], reason: '/secret is never asked for');
      },
    );

    test('has its crawl delay honoured, when longer than ours', () async {
      site.robots = 'User-agent: *\nCrawl-delay: 0.4\n';
      site.pages['/two'] = _Site.html;
      await fetcher.get(site.url('/ok'));
      await fetcher.get(site.url('/two'));
      final pages = site.log.where((r) => r.path != '/robots.txt').toList();
      expect(
        pages[1].at.difference(pages[0].at),
        greaterThanOrEqualTo(const Duration(milliseconds: 350)),
      );
    });
  });

  group('the block list', () {
    test('is asked before anything is, a robots.txt included', () async {
      final blocking = _fetcher(
        policy: SourcePolicy(blocked: [SourceRule('127.0.0.1', 'test')]),
      );
      addTearDown(blocking.close);
      final result = await blocking.get(site.url('/ok'));
      expect((result as NotFetched).reason, SkipReason.blocked);
      expect(site.log, isEmpty, reason: 'nothing at all reached the site');
    });

    test(
      'is asked of every redirect, so a way round it leads nowhere',
      () async {
        // The site is at 127.0.0.1; it sends us to localhost, which is blocked.
        site.pages['/go'] = (r) {
          r.statusCode = 301;
          r.headers.set(
            HttpHeaders.locationHeader,
            'http://localhost:${site.server.port}/ok',
          );
          r.close();
        };
        final blocking = _fetcher(
          policy: SourcePolicy(blocked: [SourceRule('localhost', 'test')]),
        );
        addTearDown(blocking.close);
        final result = await blocking.get(site.url('/go'));
        expect((result as NotFetched).reason, SkipReason.blocked);
        expect(result.url.host, 'localhost');
        expect(site.paths, [
          '/robots.txt',
          '/go',
        ], reason: 'the blocked address was never asked for');
      },
    );

    test('is asked of a robots.txt that redirects somewhere blocked', () async {
      // This site's robots.txt sends us to localhost's, which is blocked:
      // a rule we couldn't read is no rule, so the page isn't asked for.
      site.robotsRedirect = 'http://localhost:${site.server.port}/robots.txt';
      final blocking = _fetcher(
        policy: SourcePolicy(blocked: [SourceRule('localhost', 'test')]),
      );
      addTearDown(blocking.close);
      final result = await blocking.get(site.url('/ok'));
      expect((result as NotFetched).reason, SkipReason.robots);
      expect(site.paths, ['/robots.txt'], reason: 'neither it nor the page');
    });
  });

  group('a robots.txt whose connection drops', () {
    test('is tried once more, and then obeyed', () async {
      site.robotsDrops = 1;
      site.robots = 'User-agent: *\nDisallow: /ok\n';
      final result = await fetcher.get(site.url('/ok'));
      expect((result as NotFetched).reason, SkipReason.robots);
      expect(
        result.detail,
        contains('disallows'),
        reason: 'it was read the second time, and said no',
      );
      expect(site.paths.where((p) => p == '/robots.txt'), hasLength(2));
      expect(site.paths, isNot(contains('/ok')));
    });

    test(
      'is tried once more, and then the page is read if it allows',
      () async {
        site.robotsDrops = 1;
        site.robots = null;
        site.robotsStatus = 404;
        expect(await fetcher.get(site.url('/ok')), isA<Fetched>());
      },
    );

    test('is not tried more than that, and then nothing is read', () async {
      site.robotsDrops = 100;
      final result = await fetcher.get(site.url('/ok'));
      expect((result as NotFetched).reason, SkipReason.robots);
      expect(site.paths.where((p) => p == '/robots.txt'), hasLength(2));
      expect(site.paths, isNot(contains('/ok')));
    });
  });

  group('a dropped connection', () {
    /// A page whose connection is cut, [times] times, before it answers.
    void drop(String path, {required int times}) {
      var seen = 0;
      site.pages[path] = (r) {
        if (++seen <= times) {
          r
              .detachSocket(writeHeaders: false)
              .then((socket) => socket.destroy());
        } else {
          _Site.html(r);
        }
      };
    }

    test('is tried once more, after a pause, and then read', () async {
      drop('/flaky', times: 1);
      final result = await fetcher.get(site.url('/flaky'));
      expect(result, isA<Fetched>());
      expect(site.paths.where((p) => p == '/flaky'), hasLength(2));
    });

    test('is not tried more than that', () async {
      drop('/dead', times: 100);
      final result = await fetcher.get(site.url('/dead'));
      expect((result as NotFetched).reason, SkipReason.error);
      expect(site.paths.where((p) => p == '/dead'), hasLength(2));
    });

    test('is not what an answer of an error is: that is not retried', () async {
      site.pages['/broken'] = (r) {
        r.statusCode = 500;
        r.close();
      };
      final result = await fetcher.get(site.url('/broken'));
      expect((result as NotFetched).reason, SkipReason.status);
      expect(site.paths.where((p) => p == '/broken'), hasLength(1));
    });
  });

  group('redirects', () {
    test('are followed, and the page says where it ended up', () async {
      site.pages['/old'] = (r) {
        r.statusCode = 301;
        r.headers.set(HttpHeaders.locationHeader, '/ok');
        r.close();
      };
      final result = await fetcher.get(site.url('/old'));
      expect(result, isA<Fetched>());
      expect((result as Fetched).url.path, '/ok');
      expect(result.requested.path, '/old');
    });

    test('are followed only so far', () async {
      site.pages['/loop'] = (r) {
        r.statusCode = 302;
        r.headers.set(HttpHeaders.locationHeader, '/loop');
        r.close();
      };
      final result = await fetcher.get(site.url('/loop'));
      expect((result as NotFetched).reason, SkipReason.tooManyRedirects);
      // robots.txt, then six asks (the first and five redirects), then stop.
      expect(site.paths.where((p) => p == '/loop'), hasLength(6));
    });
  });

  group('politeness', () {
    test('spaces requests to one host by at least the delay we set', () async {
      final slow = _fetcher(minDelay: const Duration(milliseconds: 300));
      addTearDown(slow.close);
      site.pages['/two'] = _Site.html;
      await slow.get(site.url('/ok'));
      await slow.get(site.url('/two'));
      // robots.txt, /ok and /two: each at least the delay after the last.
      for (var i = 1; i < site.log.length; i++) {
        expect(
          site.log[i].at.difference(site.log[i - 1].at),
          greaterThanOrEqualTo(const Duration(milliseconds: 270)),
          reason: '${site.log[i - 1].path} then ${site.log[i].path}',
        );
      }
    });

    test('makes one request at a time, however it is called', () async {
      final slow = _fetcher(minDelay: const Duration(milliseconds: 200));
      addTearDown(slow.close);
      for (var i = 0; i < 3; i++) {
        site.pages['/p$i'] = _Site.html;
      }
      await Future.wait([
        for (var i = 0; i < 3; i++) slow.get(site.url('/p$i')),
      ]);
      for (var i = 1; i < site.log.length; i++) {
        expect(
          site.log[i].at.difference(site.log[i - 1].at),
          greaterThanOrEqualTo(const Duration(milliseconds: 170)),
        );
      }
    });
  });
}
