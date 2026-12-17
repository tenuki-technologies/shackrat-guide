import 'dart:io';

import 'package:guide_crawler/guide_crawler.dart';
import 'package:guide_data/facts_tree.dart';
import 'package:test/test.dart';

final _home = Uri.parse('https://club.example.org/old/');

Uri? _refresh(String meta) => ParsedPage(
  '<html><head>$meta</head><body></body></html>',
  _home,
).metaRefresh;

void main() {
  group('a refresh', () {
    test('is read from a meta tag, quoted or not', () {
      expect(
        _refresh(
          '<meta http-equiv="Refresh" content="0; url=\'https://www.example.org/x\'">',
        ),
        Uri.parse('https://www.example.org/x'),
      );
      expect(
        _refresh(
          '<meta http-equiv="refresh" content="0;URL=https://a.example/b">',
        ),
        Uri.parse('https://a.example/b'),
      );
      expect(
        _refresh(
          '<meta http-equiv="refresh" content="3, https://a.example/c">',
        ),
        Uri.parse('https://a.example/c'),
      );
    });

    test('may be relative to the page', () {
      expect(
        _refresh('<meta http-equiv="refresh" content="0; url=../new/">'),
        Uri.parse('https://club.example.org/new/'),
      );
    });

    test('is not one that waits long, or goes nowhere, or is not web', () {
      expect(
        _refresh('<meta http-equiv="refresh" content="30; url=/x">'),
        isNull,
      );
      expect(_refresh('<meta http-equiv="refresh" content="5">'), isNull);
      expect(
        _refresh(
          '<meta http-equiv="refresh" content="0; url=javascript:go()">',
        ),
        isNull,
      );
      expect(_refresh('<meta name="description" content="0; url=/x">'), isNull);
      expect(_refresh(''), isNull);
    });
  });

  group('the scan', () {
    late Directory out;
    late HttpServer seedServer, site, other;
    final siteLog = <String>[], otherLog = <String>[];

    HttpServer serve(
      HttpServer server,
      List<String> log,
      Map<String, String> pages,
    ) {
      server.listen((request) {
        log.add(request.uri.path);
        final body = pages[request.uri.path];
        final response = request.response;
        if (request.uri.path == '/robots.txt' || body == null) {
          response.statusCode = 404;
        } else {
          response.headers.contentType = ContentType.html;
          response.write(body);
        }
        response.close();
      });
      return server;
    }

    setUp(() async {
      siteLog.clear();
      otherLog.clear();
      out = Directory.systemTemp.createTempSync('meta_refresh_test');
      seedServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      site = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      other = await HttpServer.bind(InternetAddress('127.0.0.2'), 0);
      final table =
          '<table><tr><th>Call</th><th>Output</th><th>Offset</th><th>PL</th></tr>'
          '<tr><td>W0AAA</td><td>146.940</td><td>-0.6</td><td>100.0</td></tr></table>';
      serve(site, siteLog, {
        '/': '<meta http-equiv="refresh" content="0; url=/real/">',
        '/real/': '<html><body>$table</body></html>',
        '/away/':
            '<meta http-equiv="refresh" content="0; url=http://127.0.0.2:${other.port}/secret/">',
        '/loop/': '<meta http-equiv="refresh" content="0; url=/loop/">',
        '/a/': '<meta http-equiv="refresh" content="0; url=/b/">',
        '/b/': '<meta http-equiv="refresh" content="0; url=/c/">',
        '/c/': '<meta http-equiv="refresh" content="0; url=/d/">',
        '/d/': '<meta http-equiv="refresh" content="0; url=/e/">',
        '/e/': '<html><body>$table</body></html>',
      });
      serve(other, otherLog, {'/secret/': '<html><body>$table</body></html>'});
      seedServer.listen((request) {
        final response = request.response;
        response.headers.contentType = ContentType.html;
        response.write(
          '<a href="http://localhost:${site.port}${request.uri.path == '/' ? '/' : request.uri.path}">Example Repeater Council</a>',
        );
        response.close();
      });
    });

    tearDown(() async {
      for (final s in [seedServer, site, other]) {
        await s.close(force: true);
      }
      out.deleteSync(recursive: true);
    });

    Future<ScanReport> scan(
      String entry, {
      SourcePolicy policy = const SourcePolicy(blocked: []),
    }) {
      final fetcher = Fetcher(policy: policy, minDelay: Duration.zero);
      addTearDown(fetcher.close);
      return scanTo(
        out,
        fetcher: fetcher,
        options: ScanOptions(
          seed: Uri.parse('http://127.0.0.1:${seedServer.port}$entry'),
          maxCoordinators: 1,
          maxPagesPerSite: 2,
        ),
      );
    }

    List<SourceFacts> facts() =>
        FactsTree(Directory('${out.path}/facts')).readAll();

    test(
      'follows a page that only sends it on, and reads where it went',
      () async {
        await scan('/');
        expect(siteLog, containsAllInOrder(['/', '/real/']));
        expect(facts().map((f) => f.callsign), ['W0AAA']);
        expect(facts().single.pages.single.url.path, '/real/');
      },
    );

    test(
      'asks the block list of where it sends it, and goes no further',
      () async {
        await scan(
          '/away/',
          policy: SourcePolicy(blocked: [SourceRule('127.0.0.2', 'test')]),
        );
        expect(siteLog, contains('/away/'));
        expect(
          otherLog,
          isEmpty,
          reason: 'the blocked host never saw a request',
        );
        expect(facts(), isEmpty);
      },
    );

    test('does not go round in a circle', () async {
      await scan('/loop/');
      expect(siteLog.where((p) => p == '/loop/'), hasLength(1));
      expect(facts(), isEmpty);
    });

    test('does not follow a long chain of them', () async {
      await scan('/a/');
      // /a/ -> /b/ -> /c/ -> /d/ is three refreshes; /e/ would be a fourth.
      expect(siteLog, containsAllInOrder(['/a/', '/b/', '/c/', '/d/']));
      expect(siteLog, isNot(contains('/e/')));
    });
  });

  group('which pages are listings, by their own words', () {
    final home = Uri.parse('https://club.example.org/');
    List<String> found(String links) => [
      for (final c in listingCandidates(
        ParsedPage('<body>$links</body>', home),
        sites: {'club.example.org'},
        seen: {},
      ))
        c.url.path,
    ];

    test('does not lift every page under a directory with its name', () {
      expect(
        found(
          '<a href="/frequency-coordination/what-is-ctcss/">What is CTCSS?</a>'
          '<a href="/frequency-coordination/how-to-coordinate-a-repeater/">How to coordinate a repeater</a>'
          '<a href="/frequency-coordination/repeater-list/">The list</a>',
        ),
        ['/frequency-coordination/repeater-list/'],
      );
    });

    test('still reads the page that is called what it is', () {
      expect(found('<a href="/a/b/c/repeaters/">Repeaters</a>'), [
        '/a/b/c/repeaters/',
      ]);
    });
  });
}
