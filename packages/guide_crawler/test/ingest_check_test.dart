import 'dart:io';

import 'package:guide_crawler/guide_crawler.dart';
import 'package:test/test.dart';

/// A site on the loopback whose pages and robots.txt a test sets.
class _Site {
  _Site._(this.server) {
    server.listen(_handle);
  }

  static Future<_Site> start([String address = '127.0.0.1']) async =>
      _Site._(await HttpServer.bind(InternetAddress(address), 0));

  final HttpServer server;
  final asked = <String>[];

  /// What robots.txt answers; null is a 404.
  String? robots;

  /// Path -> status and body; HTML unless [types] says otherwise.
  final pages = <String, (int, String)>{};
  final types = <String, ContentType>{};

  String get host => server.address.address;
  Uri url(String path) => Uri.parse('http://$host:${server.port}$path');

  void _handle(HttpRequest request) {
    asked.add(request.uri.path);
    final response = request.response;
    if (request.uri.path == '/robots.txt') {
      response.statusCode = robots == null ? 404 : 200;
      if (robots != null) response.write(robots);
      response.close();
      return;
    }
    final page = pages[request.uri.path];
    if (page == null) {
      response.statusCode = 404;
    } else {
      response.statusCode = page.$1;
      response.headers.contentType =
          types[request.uri.path] ?? ContentType.html;
      response.write(page.$2);
    }
    response.close();
  }

  Future<void> close() => server.close(force: true);
}

const _table =
    '<table><tr><th>Call</th><th>Output</th></tr>'
    '<tr><td>W0TEST</td><td>146.940</td></tr></table>';

void main() {
  late _Site site;
  late Fetcher fetcher;

  setUp(() async {
    site = await _Site.start();
    fetcher = Fetcher(
      policy: const SourcePolicy(blocked: []),
      minDelay: Duration.zero,
      retryAfter: const Duration(milliseconds: 50),
    );
  });
  tearDown(() async {
    fetcher.close();
    await site.close();
  });

  Future<String?> check(
    Uri page, {
    String source = '127.0.0.1',
    Fetcher? using,
  }) => ingestRefusal(using ?? fetcher, page: page, source: source);

  test(
    'takes a page the crawler may fetch, on the source\'s own site',
    () async {
      site.pages['/list'] = (200, '<html><body>$_table</body></html>');
      expect(await check(site.url('/list')), isNull);
      expect(site.asked, ['/robots.txt', '/list']);
    },
  );

  test('takes a page with a frame from its own site', () async {
    site.pages['/list'] = (
      200,
      '<html><body><iframe src="/data"></iframe></body></html>',
    );
    expect(await check(site.url('/list')), isNull);
  });

  test(
    'refuses a page on another site than the source, without asking it',
    () async {
      site.pages['/list'] = (200, '<html><body>$_table</body></html>');
      final refusal = await check(
        site.url('/list'),
        source: 'council.example.org',
      );
      expect(refusal, contains('not on council.example.org'));
      expect(site.asked, isEmpty);
    },
  );

  test('refuses a page robots.txt disallows, and never asks for it', () async {
    site.robots = 'User-agent: *\nDisallow: /list\n';
    site.pages['/list'] = (200, '<html><body>$_table</body></html>');
    final refusal = await check(site.url('/list'));
    expect(refusal, contains('robots'));
    expect(site.asked, ['/robots.txt']);
  });

  test('refuses a page on the block list, and never asks the site', () async {
    final blocking = Fetcher(
      policy: SourcePolicy.parse(
        'blocked:\n  - host: 127.0.0.1\n    why: a test\n',
      ),
      minDelay: Duration.zero,
    );
    addTearDown(blocking.close);
    site.pages['/list'] = (200, '<html><body>$_table</body></html>');
    final refusal = await check(site.url('/list'), using: blocking);
    expect(refusal, contains('blocked'));
    expect(site.asked, isEmpty);
  });

  test('refuses a page that answers with a challenge (403)', () async {
    site.pages['/list'] = (403, '<html><title>Just a moment...</title></html>');
    expect(await check(site.url('/list')), contains('HTTP 403'));
  });

  test('refuses a page that answers with an error (503)', () async {
    site.pages['/list'] = (503, 'busy');
    expect(await check(site.url('/list')), contains('HTTP 503'));
  });

  test("refuses what isn't a web page", () async {
    site.pages['/list.csv'] = (200, 'Call,Output\nW0TEST,146.940\n');
    site.types['/list.csv'] = ContentType('text', 'csv');
    expect(await check(site.url('/list.csv')), contains('contentType'));
  });

  test('refuses a site that does not answer', () async {
    final gone = site.url('/list');
    await site.close();
    expect(await check(gone), contains('could not fetch'));
  });

  test('refuses a page with a frame from another site, naming it', () async {
    final other = await _Site.start('127.0.0.2');
    addTearDown(other.close);
    site.pages['/list'] = (
      200,
      '<html><body><iframe src="${other.url('/table')}"></iframe></body></html>',
    );
    final refusal = await check(site.url('/list'));
    expect(refusal, contains('frame from 127.0.0.2'));
    expect(other.asked, isEmpty, reason: 'the frame is named, not fetched');
  });

  test('the source matches its subdomains, and www. is ignored', () async {
    // Host matching is by name, so the loopback stands in for the site and
    // only the rule is under test here: a page on a subdomain is the
    // source's, and one on a different name isn't.
    site.pages['/list'] = (200, '<html><body>$_table</body></html>');
    expect(
      await check(site.url('/list'), source: '0.0.1'),
      isNull,
      reason: '127.0.0.1 ends with .0.0.1, as a subdomain would',
    );
    expect(await check(site.url('/list'), source: 'www.127.0.0.1'), isNull);
    expect(
      await check(site.url('/list'), source: '27.0.0.1'),
      contains('not on 27.0.0.1'),
      reason: 'a name that only ends the same way is not a subdomain',
    );
  });
}
