import 'dart:io';

import 'package:guide_crawler/guide_crawler.dart';
import 'package:test/test.dart';

/// A site on the loopback that answers from a table of paths and remembers
/// what it was asked.
class _Site {
  _Site._(this.server) {
    server.listen((request) {
      asked.add(request.uri.path);
      final page = pages[request.uri.path];
      final response = request.response;
      if (page == null) {
        response.statusCode = 404;
      } else {
        response.headers.contentType = ContentType.parse(page.$1);
        response.write(page.$2);
      }
      response.close();
    });
  }

  static Future<_Site> start() async =>
      _Site._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer server;
  final asked = <String>[];
  final pages = <String, (String, String)>{};

  /// The site by its number; [named] is the same machine by its name, which
  /// the crawler (comparing hosts) takes for another site.
  String get ip => 'http://127.0.0.1:${server.port}';
  String get named => 'http://localhost:${server.port}';
}

const _table =
    '<table><thead><tr><th>Call</th><th>Output</th></tr></thead>'
    '<tbody></tbody></table>';

String _page(String script) =>
    '<!doctype html><title>Directory</title>'
    '<script src="/a.js"></script><script src="/b.js"></script>'
    '<h1>Directory</h1>$_table<script>$script</script>';

/// A script that fills the table from [data].
String _loader(String data) =>
    'fetch("$data").then(r => r.text()).then(t => {'
    ' document.querySelector("tbody").innerHTML ='
    ' t.split("\\n").filter(Boolean).map(l => "<tr><td>" +'
    ' l.split(",").join("</td><td>") + "</td></tr>").join(""); });';

void main() {
  final browser = Renderer.findBrowser();
  final skip = browser == null ? 'no Chrome, Chromium or Edge here' : null;

  late _Site site;
  late _Site elsewhere;
  late Fetcher fetcher;
  late Renderer renderer;

  setUp(() async {
    site = await _Site.start();
    elsewhere = await _Site.start();
    site.pages['/a.js'] = ('text/javascript', '');
    site.pages['/b.js'] = ('text/javascript', '');
    site.pages['/robots.txt'] = ('text/plain', 'User-agent: *\nAllow: /\n');
    fetcher = Fetcher(
      policy: SourcePolicy(blocked: const []),
      minDelay: Duration.zero,
      retryAfter: Duration.zero,
    );
    renderer = Renderer(
      fetcher: fetcher,
      executablePath: browser,
      timeout: const Duration(seconds: 30),
    );
  });

  tearDown(() async {
    await renderer.close();
    fetcher.close();
    await site.server.close(force: true);
    await elsewhere.server.close(force: true);
  });

  group('rendering', () {
    test("shows what the page builds from its own site's data", () async {
      site.pages['/dir'] = ('text/html', _page(_loader('/data.csv')));
      site.pages['/data.csv'] = ('text/csv', 'W0TST,147.285\nW0TSC,146.760\n');

      final outcome = await renderer.render(Uri.parse('${site.ip}/dir'));

      expect(outcome, isA<Fetched>());
      final page = ParsedPage((outcome as Fetched).body, outcome.url);
      expect(page.tables.single.rows, [
        ['W0TST', '147.285'],
        ['W0TSC', '146.760'],
      ]);
      expect(site.asked, containsAll(['/dir', '/data.csv']));
      // The browser's requests were counted with the fetcher's own.
      expect(fetcher.requests, greaterThanOrEqualTo(4));
    }, skip: skip);

    test("asks nothing of a site that isn't the page's", () async {
      site.pages['/dir'] = (
        'text/html',
        _page(_loader('${elsewhere.named}/data.csv')),
      );
      elsewhere.pages['/data.csv'] = ('text/csv', 'W0TST,147.285\n');

      final outcome = await renderer.render(Uri.parse('${site.ip}/dir'));

      expect(outcome, isA<Fetched>());
      final page = ParsedPage((outcome as Fetched).body, outcome.url);
      expect(page.tables.expand((t) => t.rows), isEmpty);
      expect(elsewhere.asked, isEmpty);
    }, skip: skip);

    test('keeps to robots.txt for what the page loads', () async {
      site.pages['/robots.txt'] = (
        'text/plain',
        'User-agent: *\nDisallow: /data.csv\n',
      );
      site.pages['/dir'] = ('text/html', _page(_loader('/data.csv')));
      site.pages['/data.csv'] = ('text/csv', 'W0TST,147.285\n');

      final outcome = await renderer.render(Uri.parse('${site.ip}/dir'));

      expect(outcome, isA<Fetched>());
      expect(site.asked, isNot(contains('/data.csv')));
    }, skip: skip);

    test('keeps to the block list, for the page itself', () async {
      fetcher.close();
      fetcher = Fetcher(
        policy: SourcePolicy(blocked: [SourceRule('localhost', 'test')]),
        minDelay: Duration.zero,
      );
      await renderer.close();
      renderer = Renderer(fetcher: fetcher, executablePath: browser);
      site.pages['/dir'] = ('text/html', _page(_loader('/data.csv')));

      final outcome = await renderer.render(Uri.parse('${site.named}/dir'));

      expect(outcome, isA<NotFetched>());
      expect((outcome as NotFetched).reason, SkipReason.blocked);
      expect(site.asked, isEmpty);
    }, skip: skip);

    test('says so when the page is a 404', () async {
      final outcome = await renderer.render(Uri.parse('${site.ip}/nothing'));

      expect(outcome, isA<NotFetched>());
      expect(
        (outcome as NotFetched).reason,
        SkipReason.status,
        reason: outcome.detail,
      );
    }, skip: skip);

    test('does not ask for pictures or style sheets', () async {
      site.pages['/dir'] = (
        'text/html',
        '${_page('')}<img src="/p.png"><link rel="stylesheet" href="/s.css">',
      );
      site.pages['/p.png'] = ('image/png', '');
      site.pages['/s.css'] = ('text/css', '');

      await renderer.render(Uri.parse('${site.ip}/dir'));

      expect(site.asked, isNot(contains('/p.png')));
      expect(site.asked, isNot(contains('/s.css')));
    }, skip: skip);

    test('says there is no browser when there is none to start', () async {
      final none = Renderer(
        fetcher: fetcher,
        executablePath: '/no/such/browser',
      );
      site.pages['/dir'] = ('text/html', _page(''));

      final outcome = await none.render(Uri.parse('${site.ip}/dir'));

      expect(outcome, isA<NotFetched>());
      expect((outcome as NotFetched).detail, startsWith('no browser'));
      await none.close();
    });
  });

  group('wantsScripts', () {
    ParsedPage parse(String body) =>
        ParsedPage(body, Uri.parse('https://x.example/'));
    const scripts =
        '<script src="/a.js"></script><script src="/b.js"></script>';

    test('is true for a table waiting to be filled', () {
      expect(parse('<h1>Directory</h1>$_table$scripts').wantsScripts, isTrue);
    });

    test('is true for a page that says it needs JavaScript', () {
      expect(
        parse(
          '<p>${'Some words about the council. ' * 20}</p>'
          '<p>Javascript may be disabled in your browser. This page will '
          'not work without javascript.</p>$scripts',
        ).wantsScripts,
        isTrue,
      );
    });

    test('is false when the table has rows', () {
      expect(
        parse(
          '<table><tr><th>Call</th></tr><tr><td>W0TST</td></tr></table>'
          '$scripts',
        ).wantsScripts,
        isFalse,
      );
    });

    test('is false for a page with few scripts', () {
      expect(parse('<h1>Directory</h1>$_table').wantsScripts, isFalse);
    });
  });
}
