import 'dart:io';

import 'package:guide_crawler/guide_crawler.dart';
import 'package:guide_data/facts_tree.dart';
import 'package:test/test.dart';

const _page = '''
<table>
<tr><th>Point</th><th>Output</th><th>Call</th><th>PL</th><th>City</th></tr>
<tr><td>A</td><td>146.940 -</td><td>W0TST</td><td>100.0</td><td>Exampletown</td></tr>
<tr><td>B</td><td>444.100 +</td><td>W0TSB</td><td></td><td>Sampleville</td></tr>
<tr><td>B</td><td>147.000</td><td></td><td></td><td>Nowhere</td></tr>
</table>''';

void main() {
  late HttpServer server;
  late Directory dir;
  final asked = <String>[];

  setUp(() async {
    asked.clear();
    dir = Directory.systemTemp.createTempSync('read_pages');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) {
      asked.add(request.uri.toString());
      request.response.headers.contentType = ContentType.html;
      if (request.uri.path == '/robots.txt') {
        request.response.statusCode = 404;
      } else if (request.uri.path.startsWith('/list')) {
        request.response.write(_page);
      } else {
        request.response.statusCode = 404;
      }
      request.response.close();
    });
  });
  tearDown(() async {
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  });

  test('reads each page as a listing, and writes the facts by site', () async {
    final fetcher = Fetcher(
      policy: SourcePolicy(blocked: const []),
      minDelay: Duration.zero,
    );
    final tree = FactsTree(Directory('${dir.path}/facts'));
    final scanner = Scanner(fetcher: fetcher, tree: tree, ledger: Ledger());
    final base = 'http://127.0.0.1:${server.port}';

    final report = await scanner.readPages([
      Uri.parse('$base/list?state=One'),
      Uri.parse('$base/list?state=Two'),
      Uri.parse('$base/list?state=One#again'),
      Uri.parse('$base/missing'),
    ]);

    expect(report.pagesRead, 2, reason: 'a page twice, or a 404, is not read');
    expect(report.skipped, {'status': 1});
    // The same two repeaters on both pages are the same repeaters.
    final facts = tree.readAll();
    expect(facts.map((f) => f.callsign).toSet(), {'W0TST', 'W0TSB'});
    final one = facts.firstWhere((f) => f.callsign == 'W0TST');
    expect(one.inputHz, 146340000, reason: 'a sign: the standard offset');
    expect(one.inputAssumed, isTrue);
    final two = facts.firstWhere((f) => f.callsign == 'W0TSB');
    expect(two.inputHz, 449100000);
    expect(two.accessTone, isNull);
    expect(report.repeaterCount, 2);
    expect(report.withTone, 1);
    fetcher.close();
  });

  test('places a repeater given with no callsign, and notes it once', () async {
    final fetcher = Fetcher(
      policy: SourcePolicy(blocked: const []),
      minDelay: Duration.zero,
    );
    final tree = FactsTree(Directory('${dir.path}/facts'));
    final ledger = Ledger();
    // Nowhere isn't in this gazetteer, so the row can't be placed.
    final scanner = Scanner(
      fetcher: fetcher,
      tree: tree,
      ledger: ledger,
      placer: Placer(),
    );
    final base = 'http://127.0.0.1:${server.port}';

    final report = await scanner.readPages([
      Uri.parse('$base/list?state=Ohio'),
      Uri.parse('$base/list?state=Ohio&page=2'),
      Uri.parse('$base/list?state=Ohio&page=3'),
    ]);

    expect(report.unplaced, 1);
    expect(report.repeaterCount, 2);
    // The site is written after each page, all of it; the row is one row.
    final unplaced = ledger.entries.where(
      (e) => e.kind == 'unidentified-unplaced',
    );
    expect(unplaced.single.count, 1);
    fetcher.close();
  });
}
