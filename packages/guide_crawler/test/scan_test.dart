import 'dart:async';
import 'dart:io';

import 'package:guide_crawler/guide_crawler.dart';
import 'package:guide_data/facts_tree.dart';
import 'package:test/test.dart';

/// A site on the loopback, remembering what it was asked.
class _Site {
  _Site._(this.server, this.host) {
    server.listen((request) {
      final path = request.uri.hasQuery
          ? '${request.uri.path}?${request.uri.query}'
          : request.uri.path;
      log.add(path);
      final response = request.response;
      if (request.uri.path == '/robots.txt') {
        if (robots == null) {
          response.statusCode = 404;
        } else {
          response.headers.contentType = ContentType.text;
          response.write(robots);
        }
        response.close();
        return;
      }
      final body = pages[request.uri.path];
      if (body == null) {
        response.statusCode = 404;
      } else {
        response.headers.contentType = ContentType.html;
        response.write(body);
      }
      response.close();
    });
  }

  /// A site at [host], listening on [address]: all of 127.x.x.x is the
  /// loopback, and 127.0.0.2 is a different host from 127.0.0.1.
  static Future<_Site> start(
    String host, {
    String address = '127.0.0.1',
  }) async => _Site._(await HttpServer.bind(InternetAddress(address), 0), host);

  final HttpServer server;
  final String host;
  final log = <String>[];
  String? robots;
  final pages = <String, String>{};

  /// 127.0.0.1 is one site, and localhost another.
  String url(String path) => 'http://$host:${server.port}$path';
}

void main() {
  late Directory out;
  late _Site seed, councilA, councilB;
  late Fetcher fetcher;

  setUp(() async {
    out = Directory.systemTemp.createTempSync('scan_test');
    seed = await _Site.start('127.0.0.1');
    councilA = await _Site.start('localhost');
    councilB = await _Site.start('127.0.0.2', address: '127.0.0.2');

    // The seed: a page of links, by region.
    seed.pages['/'] =
        '''
      <html><head><title>Coordinators</title></head><body><ol>
        <li id="in">Indiana<ul>
          <li><a href="${councilA.url('/')}">Example Repeater Council</a></li>
          <li><a href="${councilB.url('/')}">Sample Frequency Association</a></li></ul></li>
        <li id="ky">Kentucky<ul>
          <li><a href="${councilA.url('/')}">Example Repeater Council</a></li></ul></li>
      </ol>
      <a href="http://w3.example.net/">  </a>
      <a href="http://news.example.net/">Daily news</a>
      <a href="mailto:person@example.org">Mail a person</a></body></html>''';

    // The first council: a listing page with a table, and some things it
    // can't capture; a private page its robots.txt closes; a data file.
    councilA.robots = 'User-agent: *\nDisallow: /private/\n';
    councilA.pages['/'] = '''
      <html><body><h1>Council</h1>
      <a href="/repeaters.html">Repeater directory</a>
      <a href="/private/list.html">Repeater list (members)</a>
      <a href="/list.csv">Repeater list as a spreadsheet</a>
      <a href="/terms.html">Terms of Use</a>
      <a href="/about.html">About us</a></body></html>''';
    councilA.pages['/repeaters.html'] = '''
      <html><body><p>This directory may not be copied or reproduced without written permission.</p>
      <table>
        <tr><th>Call</th><th>Output</th><th>Offset</th><th>PL</th><th>City</th><th>Color Code</th><th>Trustee</th></tr>
        <tr><td>W0TEST</td><td>146.940</td><td>-0.6</td><td>100.0</td><td>Exampletown</td><td>1</td><td>A Person</td></tr>
        <tr><td>W0TSA</td><td>444.100</td><td>+5</td><td>D023</td><td>Sampleville</td><td>2</td><td>B Person</td></tr>
      </table>
      <p>W0TSB 147.000 PL 88.5 Elsewhere</p>
      <a href="mailto:x@example.org">mail</a></body></html>''';
    councilA.pages['/private/list.html'] =
        '<table><tr><th>Call</th><th>Output</th></tr><tr><td>W0NOPE</td><td>146.520</td></tr></table>';

    // The second council: a table that leaves out the input, in a shape
    // the first doesn't have, on the same page it's linked at.
    councilB.pages['/'] = '''
      <html><body><table>
        <tr><th>Repeater Call</th><th>Freq</th><th>Tone</th></tr>
        <tr><td>K9ABC</td><td>145.230-</td><td>131.8</td></tr>
        <tr><td>K9ABD</td><td>145.450</td><td>none</td></tr>
      </table></body></html>''';

    fetcher = Fetcher(
      policy: const SourcePolicy(blocked: []),
      minDelay: Duration.zero,
    );
  });

  tearDown(() async {
    fetcher.close();
    for (final s in [seed, councilA, councilB]) {
      await s.server.close(force: true);
    }
    out.deleteSync(recursive: true);
  });

  Future<ScanReport> scan({int maxCoordinators = 5, int maxPages = 5}) =>
      scanTo(
        out,
        fetcher: fetcher,
        options: ScanOptions(
          seed: Uri.parse(seed.url('/')),
          maxCoordinators: maxCoordinators,
          maxPagesPerSite: maxPages,
        ),
      );

  FactsTree tree() => FactsTree(Directory('${out.path}/facts'));

  test(
    'finds the coordinators on the seed, once each, with their regions',
    () async {
      final report = await scan();
      expect(
        [for (final c in report.coordinators) c.site],
        ['localhost', '127.0.0.2'],
      );
      expect(report.coordinators.first.regions, {'Indiana', 'Kentucky'});
      expect(report.coordinators.first.name, 'Example Repeater Council');
      final yaml = File('${out.path}/coordinators.yaml').readAsStringSync();
      expect(yaml, contains('regions: ["Indiana","Kentucky"]'));
      expect(yaml, isNot(contains('news.example.net')));
      expect(yaml, isNot(contains('person@example.org')));
    },
  );

  test(
    'reads the tables it is let into, into the facts tree, by site',
    () async {
      final report = await scan();
      final all = tree().readAll();
      expect(all.map((f) => f.relativePath).toSet(), {
        'w0test/146.940/localhost.yaml',
        'w0tsa/444.100/localhost.yaml',
        'k9abc/145.230/127.0.0.2.yaml',
        'k9abd/145.450/127.0.0.2.yaml',
      });
      expect(report.repeaters, {'localhost': 2, '127.0.0.2': 2});
      final one = all.firstWhere((f) => f.callsign == 'W0TEST');
      expect(one.inputHz, 146340000);
      expect(one.location!.city, 'Exampletown');
      expect(one.pages.single.url.path, '/repeaters.html');
      expect(one.pages.single.excerpt, isNull);
      // A sign after the frequency and no size: the band's standard offset,
      // marked as assumed.
      final assumed = all.firstWhere((f) => f.callsign == 'K9ABC');
      expect(assumed.inputHz, 144630000);
      expect(assumed.inputAssumed, isTrue);
      expect(one.inputAssumed, isFalse);
    },
  );

  test('never asks for what robots.txt closes', () async {
    await scan();
    expect(councilA.log, isNot(contains('/private/list.html')));
    expect(councilA.log, contains('/robots.txt'));
    expect(tree().readAll().any((f) => f.callsign == 'W0NOPE'), isFalse);
  });

  test('never asks for a blocked site', () async {
    fetcher.close();
    fetcher = Fetcher(
      policy: SourcePolicy(blocked: [SourceRule('localhost', 'test')]),
      minDelay: Duration.zero,
    );
    final report = await scan();
    expect(councilA.log, isEmpty);
    expect(tree().sources(), {'127.0.0.2'});
    expect(report.skipped['blocked'], greaterThan(0));
  });

  test('keeps to as many sites and pages as it is told', () async {
    final report = await scan(maxCoordinators: 1, maxPages: 1);
    expect(report.visited, ['localhost']);
    expect(councilB.log, isEmpty, reason: 'the second site is not visited');
    expect(
      councilA.log.where((p) => p == '/repeaters.html'),
      isEmpty,
      reason: 'one page a site: only the one the seed linked to',
    );
  });

  test('keeps track of the structured data it could not capture', () async {
    await scan();
    final ledger = File('${out.path}/uncaptured.yaml').readAsStringSync();
    expect(ledger, contains('"table-column"'));
    expect(ledger, contains('"Color Code"'));
    expect(ledger, contains('"personal-column"'));
    expect(ledger, contains('"Trustee"'));
    expect(ledger, contains('"data-file"'));
    expect(ledger, contains('"csv"'));
    expect(ledger, contains('"copying-notice"'));
    expect(ledger, contains('"terms-link"'));
    expect(ledger, contains('"frequency-text"'));
    expect(ledger, contains('W0TSB 147.000'));
    expect(ledger, contains('"contact-email"'));
    expect(ledger, contains('"offset-assumed"'));
    expect(ledger, contains('"skipped-page"'));
    // The people stay out of it.
    expect(ledger, isNot(contains('A Person')));
    expect(ledger, isNot(contains('person@example.org')));
    expect(ledger, isNot(contains('x@example.org')));
  });

  test('says so when the seed cannot be read', () async {
    final report = await scanTo(
      out,
      fetcher: fetcher,
      options: ScanOptions(seed: Uri.parse(seed.url('/missing'))),
    );
    expect(report.pagesRead, 0);
    expect(report.coordinators, isEmpty);
    expect(report.skipped['status'], 1);
  });

  test('writes the same facts when it is run again', () async {
    await scan();
    final first = [for (final f in tree().readAll()) f.toYaml()]..sort();
    // Re-running replaces what each site said; nothing doubles.
    await scan();
    final second = [for (final f in tree().readAll()) f.toYaml()]..sort();
    expect(second.length, first.length);
    expect(
      second.map((y) => y.replaceAll(RegExp(r'"retrievedAt":"[^"]*"'), '')),
      first.map((y) => y.replaceAll(RegExp(r'"retrievedAt":"[^"]*"'), '')),
    );
  });

  test('taking a site out of the tree leaves the others', () async {
    await scan();
    expect(tree().removeSource('localhost'), 2);
    expect(tree().sources(), {'127.0.0.2'});
  });
}
