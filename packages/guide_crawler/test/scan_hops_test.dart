import 'dart:io';

import 'package:guide_crawler/guide_crawler.dart';
import 'package:guide_data/facts_tree.dart';
import 'package:guide_data/guide_data.dart';
import 'package:test/test.dart';

/// A site whose listing is two hops from its home page, with offset and tone
/// in it, and an expired list on the home page itself: the shape that one
/// real coordinator's site has, invented.
class _Site {
  _Site(this.server) {
    server.listen((request) {
      log.add(
        request.uri.hasQuery
            ? '${request.uri.path}?${request.uri.query}'
            : request.uri.path,
      );
      final response = request.response;
      final body = pages[request.uri.path];
      if (request.uri.path == '/robots.txt' || body == null) {
        response.statusCode = 404;
      } else {
        response.headers.contentType = ContentType.html;
        response.write(body);
      }
      response.close();
    });
  }

  final HttpServer server;
  final log = <String>[];
  final pages = <String, String>{};
  String url(String path) => 'http://localhost:${server.port}$path';
}

void main() {
  late Directory out;
  late HttpServer seedServer;
  late _Site site;
  late Fetcher fetcher;

  setUp(() async {
    out = Directory.systemTemp.createTempSync('scan_hops_test');
    seedServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    site = _Site(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

    seedServer.listen((request) {
      final response = request.response;
      if (request.uri.path == '/') {
        response.headers.contentType = ContentType.html;
        response.write(
          '<ul><li id="in">Indiana<ul><li>'
          '<a href="${site.url('/')}">Example Repeater Council</a>'
          '</li></ul></li></ul>',
        );
      } else {
        response.statusCode = 404;
      }
      response.close();
    });

    // Home: a menu, an expired list, and links to the directory and to
    // detail pages by id.
    site.pages['/'] = '''
      <html><body>
      <a href="/procedures/">Procedures</a>
      <a href="/repeaters/">Repeater directory</a>
      <table>
        <tr><th>Expired</th><th>Repeater</th><th>City</th></tr>
        <tr><td>14.67 yrs</td><td><a href="/details/?id=1">145.25<br>W0OLD</a></td><td>Oldtown</td></tr>
        <tr><td>8.9 yrs</td><td><a href="/details/?id=2">443.3<br>W0OLE</a></td><td>Oldville</td></tr>
      </table></body></html>''';
    // The directory: a page of links to the listing, and to detail pages.
    site.pages['/repeaters/'] = '''
      <html><body><h1>Repeater directory</h1>
      <a href="/repeaters/all/">All repeaters, by frequency</a>
      <a href="/details/?id=1">W0OLD</a><a href="/details/?id=3">W0TEST</a></body></html>''';
    // The listing, two hops from home: offset and tone, one with neither.
    site.pages['/repeaters/all/'] = '''
      <html><body><table>
        <tr><th></th><th>Frequency</th><th>Offset</th><th>Callsign</th><th>Status</th><th>City</th><th>Attributes</th></tr>
        <tr><td>Details</td><td>146.94</td><td>-0.6</td><td>W0TEST</td><td>Operational</td><td>Exampletown</td><td>input tone: 100.0, output tone: 100.0, RACES</td></tr>
        <tr><td>Details</td><td>29.64</td><td>-0.1</td><td>W0TSA</td><td>Operational</td><td>Sampleville</td><td>input tone: 0, output tone: 0, linked</td></tr>
        <tr><td>Details</td><td>147.00</td><td>+0.6</td><td>W0TSB</td><td>Operational</td><td>Elsewhere</td><td></td></tr>
      </table></body></html>''';
    site.pages['/details/'] = '<html><body><p>One repeater.</p></body></html>';

    fetcher = Fetcher(
      policy: const SourcePolicy(blocked: []),
      minDelay: Duration.zero,
    );
  });

  tearDown(() async {
    fetcher.close();
    await seedServer.close(force: true);
    await site.server.close(force: true);
    out.deleteSync(recursive: true);
  });

  Future<ScanReport> scan(int maxPages) => scanTo(
    out,
    fetcher: fetcher,
    options: ScanOptions(
      seed: Uri.parse('http://127.0.0.1:${seedServer.port}/'),
      maxCoordinators: 1,
      maxPagesPerSite: maxPages,
    ),
  );

  List<SourceFacts> facts() =>
      FactsTree(Directory('${out.path}/facts')).readAll();

  test(
    'reaches a listing two hops from the home page, and reads offset and tone',
    () async {
      final report = await scan(3);
      expect(
        site.log,
        containsAllInOrder(['/', '/repeaters/', '/repeaters/all/']),
      );
      final byCall = {for (final f in facts()) f.callsign: f};
      expect(byCall['W0TEST']!.inputHz, 146340000);
      expect((byCall['W0TEST']!.accessTone as Ctcss).hz, 100.0);
      expect(byCall['W0TSA']!.inputHz, 29540000);
      expect(byCall['W0TSA']!.accessTone, isA<NoTone>());
      expect(byCall['W0TSB']!.inputHz, 147600000);
      expect(byCall['W0TSB']!.accessTone, isNull);
      // What is and isn't complete is counted: offset and tone are required.
      expect(
        report.withInput,
        5,
        reason: 'the two expired rows have the standard offset assumed',
      );
      expect(report.withTone, 2);
      expect(report.withBoth, 2);
    },
  );

  test('keeps a repeater\'s expiry as a fact, with how long ago', () async {
    final report = await scan(3);
    final old = facts().firstWhere((f) => f.callsign == 'W0OLD');
    expect(old.coordination!.expired, isTrue);
    expect(old.coordination!.yearsExpired, 14.67);
    expect(old.location!.city, 'Oldtown');
    expect(
      facts().firstWhere((f) => f.callsign == 'W0TEST').coordination,
      isNull,
    );
    expect(report.expired, 2);
  });

  test('prefers the directory to pages about one repeater', () async {
    await scan(3);
    expect(
      site.log.any((p) => p.startsWith('/details/')),
      isFalse,
      reason: 'the directory and the listing come first, and use the pages',
    );
  });

  test(
    'stops at the page limit, so the listing is not reached with two',
    () async {
      await scan(2);
      expect(site.log, isNot(contains('/repeaters/all/')));
      expect(facts().any((f) => f.callsign == 'W0TEST'), isFalse);
    },
  );
}
