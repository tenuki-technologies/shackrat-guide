import 'dart:io';

import 'package:guide_crawler/guide_crawler.dart';
import 'package:guide_data/facts_tree.dart';
import 'package:guide_data/guide_data.dart';
import 'package:test/test.dart';

/// Rows as copying a table off a page pastes them -- tab-separated, with a
/// title and a footer around them -- for invented repeaters.
const _pasted =
    'Example Council - Coordinated Repeaters\n'
    'Search:\n'
    '\n'
    'W0TST\tFM\t144.5050 O\t145.1050\t(Private)\tCoordinated\tExampletown\tNorth\n'
    'W0TSB\tFM Fusion\t144.8950 +\t145.4950\t107.2\tCoordinated\tSampleville\tNorth\n'
    'W0TSC\tD-Star\t146.1150 +\t146.7150\t\tCoordinated\tOtherton\tSouth\n'
    'W0TSD\tFM\t145.1200 -\t144.5200\t100.0 CC:1\tTest Coordination\tTownsend\tSouth\n'
    'W0TSE\tFM\t146.0250 +\t146.6250\tDCS:205\tCoordinated\tHillside\tNorth\n'
    'W0TSF\tFM\t147.0000 +\t147.6000\t(Closed)\tCoordinated\tRiverton\tSouth\n'
    'Unknown\tFM\t146.7400 -\t146.1400\t\tCoordinated\tNowhere\tSouth\n'
    'W0TSG\tNFM\t146.9400 -\t\t131.8\tCoordinated\tNo Input\tNorth\n'
    'W0TSG\tNFM\t146.9400 -\t146.3400\t\tCoordinated\tSecond Site\tNorth\n'
    'W0TSH\tFM\t147.1000 O\t\t100.0\tCoordinated\tOdd Split\tSouth\n'
    'Page:\n1\n   1 - 10 / 10 (10)   Rows:\n';

const _headers = [
  'Callsign',
  'Mode',
  'Output',
  'Input',
  'PL',
  'Coordination',
  'City',
  'Area',
];

void main() {
  late Directory dir;
  late FactsTree tree;
  final page = Uri.parse('https://council.example.org/repeaters/');
  final on = DateTime.utc(2026, 10, 12);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('ingest');
    tree = FactsTree(Directory('${dir.path}/facts'));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  IngestReport ingest(Ledger ledger) => ingestTable(
    parseDelimited(_pasted),
    headers: _headers,
    source: 'council.example.org',
    page: page,
    on: on,
    tree: tree,
    ledger: ledger,
    sha256: 'abc123',
  );

  group('splitting pasted text', () {
    test('at tabs, leaving blank cells and dropping blank lines', () {
      final rows = parseDelimited('a\t\tc\n\nd\te\t\n');
      expect(rows, [
        ['a', '', 'c'],
        ['d', 'e', ''],
      ]);
    });

    test('at commas, with quoted cells', () {
      expect(
        parseDelimited('W0TST,"Town, State","say ""hi"""', delimiter: ','),
        [
          ['W0TST', 'Town, State', 'say "hi"'],
        ],
      );
    });

    test('with any line ending', () {
      expect(parseDelimited('a\tb\r\nc\td\re\tf'), [
        ['a', 'b'],
        ['c', 'd'],
        ['e', 'f'],
      ]);
    });
  });

  group('reading a table that was pasted', () {
    test(
      'writes the repeaters as facts of the source, credited to the page',
      () {
        final report = ingest(Ledger());

        expect(report.repeaters, 8);
        expect(report.rowsSkipped, 0);
        expect(
          report.unplaced,
          1,
          reason: 'a row with no callsign, and nothing to place it by',
        );
        final facts = {for (final f in tree.readAll()) f.callsign: f};
        expect(facts.keys.toSet(), {
          'W0TST',
          'W0TSB',
          'W0TSC',
          'W0TSD',
          'W0TSE',
          'W0TSF',
          'W0TSG',
          'W0TSH',
        });
        final one = facts['W0TSB']!;
        expect(one.source, 'council.example.org');
        expect(one.pages.single.url, page);
        expect(one.pages.single.retrievedAt, on);
        // Copied by a person, and tied to the text we were given.
        expect(one.pages.single.how, EvidenceHow.copied);
        expect(one.pages.single.sha256, 'abc123');
        expect(one.toYaml(), contains('"how":"copied"'));
        expect(one.toYaml(), contains('"sha256":"abc123"'));
        expect(one.inputHz, 145495000);
        expect(one.inputAssumed, isFalse);
        expect((one.accessTone as Ctcss).hz, 107.2);
        expect(one.modes, {RepeaterMode.fm, RepeaterMode.fusion});
        expect(one.location!.city, 'Sampleville');
      },
    );

    test('takes an input given, even for an odd split marked O', () {
      ingest(Ledger());
      final facts = {for (final f in tree.readAll()) f.callsign: f};
      expect(facts['W0TST']!.outputHz, 144505000);
      expect(facts['W0TST']!.inputHz, 145105000);
      expect(facts['W0TST']!.inputAssumed, isFalse);
    });

    test(
      'does not assume the standard offset for an odd split with no input',
      () {
        final ledger = Ledger();
        ingest(ledger);
        final facts = {for (final f in tree.readAll()) f.callsign: f};
        expect(facts['W0TSH']!.inputHz, isNull);
        expect(ledger.entries.any((e) => e.kind == 'offset-odd'), isTrue);
      },
    );

    test('assumes the standard offset where there is no input and no O', () {
      ingest(Ledger());
      final facts = {for (final f in tree.readAll()) f.callsign: f};
      // 146.940 -: the sign, with the standard size for the band.
      expect(facts['W0TSG']!.inputHz, 146340000);
    });

    test(
      'reads (Private) and (Closed) as no tone said, not an unknown one',
      () {
        final ledger = Ledger();
        ingest(ledger);
        final facts = {for (final f in tree.readAll()) f.callsign: f};
        expect(facts['W0TST']!.accessTone, isNull);
        expect(facts['W0TSF']!.accessTone, isNull);
        expect(
          ledger.entries.where(
            (e) => e.kind == 'unparsed-value' && e.label == 'tone',
          ),
          isEmpty,
        );
      },
    );

    test(
      'takes the tone before a colour code, and a DCS code written DCS:n',
      () {
        ingest(Ledger());
        final facts = {for (final f in tree.readAll()) f.callsign: f};
        expect((facts['W0TSD']!.accessTone as Ctcss).hz, 100.0);
        expect((facts['W0TSE']!.accessTone as Dcs).code, 205);
      },
    );

    test('leaves out a title, a footer and a row with no callsign', () {
      final report = ingest(Ledger());
      // The title, "Search:", "Page:", "1" and the count line.
      expect(report.otherLines, 5);
      expect(report.rowLines, 10);
    });

    test('joins rows for one repeater, which says what each said', () {
      ingest(Ledger());
      final one = tree.readAll().firstWhere((f) => f.callsign == 'W0TSG');
      // One row had no input and a tone, the other an input and no tone.
      expect((one.accessTone as Ctcss).hz, 131.8);
      expect(one.inputHz, isNotNull);
    });

    test('is the same, run again', () {
      ingest(Ledger());
      final first = tree.readAll().map((f) => f.toYaml()).toList()..sort();
      ingest(Ledger());
      final again = tree.readAll().map((f) => f.toYaml()).toList()..sort();
      expect(again, first);
    });
  });

  group('the readings that made this possible', () {
    test('an O after a frequency is an odd split, with no sign', () {
      final r = parseMegahertz('144.5050 O')!;
      expect(r.hz, 144505000);
      expect(r.sign, isNull);
      expect(r.odd, isTrue);
      expect(parseMegahertz('146.940-')!.odd, isFalse);
    });

    test('tones: private, closed, a colour code, DCS:n', () {
      expect(readTone('(Private)'), isA<ToneBlank>());
      expect(readTone('(Closed)'), isA<ToneBlank>());
      expect((readTone('100.0 CC:1') as ToneFound).tone, isA<Ctcss>());
      expect((readTone('DCS:205') as ToneFound).tone, isA<Dcs>());
      expect(readTone('CC:1'), isA<ToneUnclear>());
      expect(readTone('DCS:000'), isA<ToneUnclear>());
      expect(readTone('4.0'), isA<ToneUnclear>());
    });
  });
}
