import 'package:guide_crawler/guide_crawler.dart';
import 'package:guide_data/guide_data.dart';
import 'package:test/test.dart';

/// Tables as sites actually lay them out, invented: the shapes a reader that
/// only trusts headings would miss.
final _page = Uri.parse('https://club.example.org/repeaters');

ParsedPage _html(String body) =>
    ParsedPage('<html><body>$body</body></html>', _page);

void main() {
  group('a header after its rows', () {
    test('is still the header, and the rows are the rows', () {
      // How a script that builds a table can leave it in the document.
      final table = _html('''
        <table><tbody>
          <tr><td>147.015</td><td>147.615</td><td>W0TST</td></tr>
          <tr><td>147.030</td><td>147.630</td><td>W0TSB</td></tr>
        </tbody>
        <thead><tr><th>Output</th><th>Input</th><th>Callsign</th></tr></thead>
        <tfoot><tr><th>Output</th><th>Input</th><th>Callsign</th></tr></tfoot>
        </table>''').tables.single;
      expect(table.headers, ['Output', 'Input', 'Callsign']);
      expect(table.rows, [
        ['147.015', '147.615', 'W0TST'],
        ['147.030', '147.630', 'W0TSB'],
      ]);
    });
  });

  group('cells', () {
    test('split where a line break or another element begins', () {
      final table = _html('''
        <table><tr><th>Repeater</th><th>City</th></tr>
        <tr><td>145.25<br>W0TEST</td><td><p>Exampletown</p><p>IN</p></td></tr>
        <tr><td><b>147</b>.00<br/>W0TSA</td><td><span>Sample</span><span>ville</span></td></tr>
        </table>''').tables.single;
      expect(table.rows[0], ['145.25 W0TEST', 'Exampletown IN']);
      // Inline markup doesn't split a word.
      expect(table.rows[1], ['147.00 W0TSA', 'Sampleville']);
    });

    test('are not split by a bare number and a unit', () {
      final table = _html('''
        <table><tr><th>A</th><th>B</th></tr>
        <tr><td>14.67 <i>yrs</i></td><td>x</td></tr></table>''').tables.single;
      expect(table.rows.single.first, '14.67 yrs');
    });
  });

  group('headers', () {
    test('skip a title row spread across the table', () {
      final table = _html('''
        <table>
          <tr><th colspan="3">Two Meters</th></tr>
          <tr><th>Call</th><th>Output</th><th>PL</th></tr>
          <tr><td>W0TEST</td><td>146.940</td><td>100.0</td></tr>
        </table>''').tables.single;
      expect(table.headers, ['Call', 'Output', 'PL']);
      expect(table.rows, [
        ['W0TEST', '146.940', '100.0'],
      ]);
    });

    test('skip several title rows', () {
      final table = _html('''
        <table>
          <tr><td colspan="2">Club</td></tr>
          <tr><td colspan="2">Club</td></tr>
          <tr><td>Call</td><td>Output</td></tr>
          <tr><td>W0TEST</td><td>146.940</td></tr>
        </table>''').tables.single;
      expect(table.headers, ['Call', 'Output']);
    });

    test('keep a table of one column, which is a list and not a title', () {
      final tables = _html(
        '''
        <table><tr><th>Name</th></tr><tr><td>One</td></tr><tr><td>Two</td></tr></table>''',
      ).tables;
      expect(tables.single.headers, ['Name']);
      expect(tables.single.rows, [
        ['One'],
        ['Two'],
      ]);
    });
  });

  group('reading a repeater table', () {
    TableReading read(
      List<String> headers,
      List<List<String>> rows, [
      Ledger? ledger,
    ]) => readRepeaterTable(
      TableData(headers, rows),
      page: _page,
      ledger: ledger ?? Ledger(),
    );

    test('takes frequency and callsign from one column that holds both', () {
      final ledger = Ledger();
      final reading = read(
        ['Expired', 'Repeater', 'City', 'Sponsor', 'Trustee'],
        [
          ['14.67 yrs', '145.25 W0TEST', 'Exampletown', 'W0TEST', 'A Person'],
          ['8.92 yrs', '443.3 W0TSA', 'Sampleville', 'R.F.HSV', 'B Person'],
          ['1.02 yrs', '146.85 W0TSB', 'Elsewhere', 'W0TSB', 'C Person'],
        ],
        ledger,
      );
      expect(reading.repeaters.map((r) => (r.callsign, r.outputHz)), [
        ('W0TEST', 145250000),
        ('W0TSA', 443300000),
        ('W0TSB', 146850000),
      ]);
      expect(reading.repeaters.first.location!.city, 'Exampletown');
      // "Expired" is a fact of its own: kept, not left to the ledger.
      final coordination = reading.repeaters.first.coordination!;
      expect(coordination.expired, isTrue);
      expect(coordination.yearsExpired, 14.67);
      expect(reading.repeaters[1].coordination!.yearsExpired, 8.92);
      expect(
        ledger.entries.any((e) => e.label == 'Expired'),
        isFalse,
        reason: 'it was captured',
      );
      expect(ledger.toYaml(), isNot(contains('A Person')));
    });

    test(
      'reads offset and tone out of a cell of "key: value" pairs and flags',
      () {
        final ledger = Ledger();
        final reading = read(
          [
            '',
            'Frequency',
            'Offset',
            'Callsign',
            'Status',
            'City',
            'Attributes',
          ],
          [
            [
              'Details',
              '29.64',
              '-0.1',
              'W0TEST',
              'Operational',
              'Exampletown',
              'input tone: 0, output tone: 0, emergency power, linked',
            ],
            [
              'Details',
              '29.66',
              '-0.1',
              'W0TSA',
              'Suspected off-the-air',
              'Sampleville',
              'input tone: 118.8, output tone: 118.8, RACES',
            ],
            [
              'Details',
              '53.03',
              '-1',
              'W0TSB',
              'Operational',
              'Elsewhere',
              'input tone: 0, output tone: 118.8',
            ],
            [
              'Details',
              '146.94',
              '-0.6',
              'W0TSC',
              'Operational',
              'Anywhere',
              '',
            ],
          ],
          ledger,
        );
        final byCall = {for (final r in reading.repeaters) r.callsign: r};
        // The offset is a column of its own, in megahertz.
        expect(byCall['W0TEST']!.inputHz, 29540000);
        expect(byCall['W0TSB']!.inputHz, 52030000);
        expect(byCall['W0TSC']!.inputHz, 146340000);
        // The input tone, zero meaning none; the output tone isn't ours.
        expect(byCall['W0TEST']!.accessTone, isA<NoTone>());
        expect((byCall['W0TSA']!.accessTone as Ctcss).hz, 118.8);
        expect(byCall['W0TSB']!.accessTone, isA<NoTone>());
        expect(byCall['W0TSC']!.accessTone, isNull, reason: 'it was not given');
        expect(byCall['W0TEST']!.status, RepeaterStatus.operational);
        expect(
          byCall['W0TSA']!.status,
          isNull,
          reason: '"suspected" is a hedge, not a status',
        );
        // Flags and the output tone are noted, counted.
        LedgerEntry find(String kind, String label) => ledger.entries
            .firstWhere((e) => e.kind == kind && e.label == label);
        expect(find('table-flag', 'emergency power').count, 1);
        expect(find('table-flag', 'RACES').count, 1);
        expect(find('table-attribute', 'output tone').count, 3);
        // The attributes column is read, not mistaken for anything else or
        // listed as one that fits no field.
        expect(ledger.entries.any((e) => e.label == 'Attributes'), isFalse);
      },
    );

    test(
      'does not take a column of "key: value" cells for a frequency column',
      () {
        final reading = read(
          ['Call', 'Info'],
          [
            ['W0TEST', 'input tone: 118.8, output tone: 118.8'],
            ['W0TSA', 'input tone: 100.0, output tone: 100.0'],
          ],
        );
        expect(
          reading.repeaters,
          isEmpty,
          reason: '118.8 is a tone here, and no output frequency was given',
        );
      },
    );

    test('knows which expiry it was told by the heading\'s tense', () {
      final past = read(
        ['Call', 'Output', 'Coordination expired'],
        [
          ['W0TEST', '146.940', '2019-03-01'],
          ['W0TSA', '147.000', '3/15/2020'],
        ],
      ).repeaters;
      expect(past[0].coordination!.expired, isTrue);
      expect(past[0].coordination!.expiresOn, DateTime.utc(2019, 3, 1));
      expect(past[1].coordination!.expiresOn, DateTime.utc(2020, 3, 15));

      final ledger0 = Ledger();
      final future = read(
        ['Call', 'Output', 'Expires'],
        [
          ['W0TEST', '146.940', '2031-01-31'],
          ['W0TSA', '147.000', '2 yrs'],
        ],
        ledger0,
      ).repeaters;
      expect(
        future[0].coordination!.expired,
        isNull,
        reason: 'a date ahead is not an expiry that has happened',
      );
      expect(future[0].coordination!.expiresOn, DateTime.utc(2031, 1, 31));
      expect(
        future[1].coordination,
        isNull,
        reason: '"2 yrs" under "Expires" could be a term or time left',
      );
      expect(
        ledger0.entries.any(
          (e) => e.kind == 'unparsed-value' && e.label == 'coordination expiry',
        ),
        isTrue,
      );
    });

    test('knows a frequency column and a callsign column by their values', () {
      final reading = read(
        ['Pair', 'ID', 'Where'],
        [
          ['146.940', 'W0TEST', 'Exampletown'],
          ['147.000', 'W0TSA', 'Sampleville'],
          ['444.100', 'W0TSB', 'Elsewhere'],
        ],
      );
      expect(reading.repeaters.map((r) => (r.callsign, r.outputHz)), [
        ('W0TEST', 146940000),
        ('W0TSA', 147000000),
        ('W0TSB', 444100000),
      ]);
    });

    test('does not take a column of mostly other things for either', () {
      final ledger = Ledger();
      final reading = read(
        ['Notes', 'Contact'],
        [
          ['meets Thursday', 'see web'],
          ['net at 8', 'see web'],
        ],
        ledger,
      );
      expect(reading.repeaters, isEmpty);
      expect(ledger.entries.single.kind, 'other-table');
    });

    test('says a table has frequencies and no callsigns', () {
      final ledger = Ledger();
      final reading = read(
        ['Output', 'City'],
        [
          ['146.940', 'Exampletown'],
          ['147.000', 'Sampleville'],
        ],
        ledger,
      );
      expect(reading.repeaters, isEmpty);
      expect(ledger.entries.single.kind, 'frequency-table-without-callsign');
    });

    test('says nothing of a menu of one column', () {
      final ledger = Ledger();
      expect(
        read(
          ['Home'],
          [
            ['Coordinators'],
            ['Policies'],
          ],
          ledger,
        ).repeaters,
        isEmpty,
      );
      expect(ledger.isEmpty, isTrue);
    });

    test('reads a combined cell only where most of the column has both', () {
      // The combined reading needs most of the column to hold both.
      final reading = read(
        ['Repeater', 'Mode'],
        [
          ['145.25 W0TEST', 'FM'],
          ['147.000', 'FM'],
          ['W0TSB', 'FM'],
        ],
      );
      expect(
        reading.repeaters,
        isEmpty,
        reason: 'one of three is not "most"; none is read, none is guessed',
      );
    });
  });
}
