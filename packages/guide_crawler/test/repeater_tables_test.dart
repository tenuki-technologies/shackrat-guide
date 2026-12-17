import 'package:guide_crawler/guide_crawler.dart';
import 'package:guide_data/guide_data.dart';
import 'package:test/test.dart';

final _page = Uri.parse('https://club.example.org/repeaters');

TableData _table(List<String> headers, List<List<String>> rows) =>
    TableData(headers, rows);

void main() {
  group('a frequency', () {
    test('is whole hertz, to the digit', () {
      expect(parseMegahertz('147.015')!.hz, 147015000);
      expect(parseMegahertz('146.94')!.hz, 146940000);
      expect(parseMegahertz('927.1375 MHz')!.hz, 927137500);
      expect(parseMegahertz('1294.5')!.hz, 1294500000);
      expect(parseMegahertz('53.010')!.hz, 53010000);
      expect(parseMegahertz('146.999999')!.hz, 146999999);
    });

    test('keeps the sign that follows it', () {
      expect(parseMegahertz('147.015+')!.sign, 1);
      expect(parseMegahertz('147.015 -')!.sign, -1);
      expect(parseMegahertz('147.015')!.sign, isNull);
    });

    test('is not anything else', () {
      for (final text in [
        '',
        'W0TEST',
        '147',
        '147,015',
        '5.000',
        '1500.000',
        '147.0150001',
        'x147.015',
        '147.015 DMR',
      ]) {
        expect(parseMegahertz(text), isNull, reason: text);
      }
    });
  });

  group('an offset', () {
    test('is a sign, a size, or both', () {
      expect(parseOffset('+')!.signOnly, isTrue);
      expect(parseOffset('-')!.sign, -1);
      expect(parseOffset('+0.6')!.hz, 600000);
      expect(parseOffset('-5')!.hz, 5000000);
      expect(parseOffset('-5.0 MHz')!.hz, 5000000);
      expect(parseOffset('+600 kHz')!.hz, 600000);
      expect(
        parseOffset('+600')!.hz,
        600000,
        reason: 'a big bare number is kilohertz',
      );
      expect(parseOffset('+1.6')!.hz, 1600000);
      expect(parseOffset('0')!.hz, 0);
    });

    test(
      'says when there is a size and no sign, and when it is "standard"',
      () {
        expect(parseOffset('0.6')!.sign, isNull);
        expect(parseOffset('0.6')!.hz, 600000);
        expect(parseOffset('Std')!.standard, isTrue);
      },
    );

    test('is not anything else', () {
      for (final text in ['', 'simplex?', '+0.6 or 1.6', '1.2345678']) {
        expect(parseOffset(text), isNull, reason: text);
      }
    });
  });

  group('a tone', () {
    Tone? tone(String text) => switch (readTone(text)) {
      ToneFound(:final tone) => tone,
      _ => null,
    };

    test('is a CTCSS tone only if it is a standard one', () {
      expect((tone('100.0') as Ctcss).hz, 100.0);
      expect((tone('100') as Ctcss).hz, 100.0);
      expect((tone('PL 88.5') as Ctcss).hz, 88.5);
      expect((tone('141.3 Hz') as Ctcss).hz, 141.3);
      expect((tone('254.1') as Ctcss).hz, 254.1);
      expect(
        readTone('100.5'),
        isA<ToneUnclear>(),
        reason: 'not a standard tone',
      );
      expect(readTone('99'), isA<ToneUnclear>());
    });

    test('is a DCS code however it is written', () {
      expect((tone('D023') as Dcs).code, 23);
      expect((tone('DCS 071') as Dcs).code, 71);
      expect((tone('023 DCS') as Dcs).code, 23);
      expect((tone('D411N') as Dcs).code, 411);
      expect(readTone('D999'), isA<ToneUnclear>());
    });

    test('is only a tone repeaters use: the standard lists', () {
      // Extended tones some radios offer, which no repeater uses.
      for (final hz in ['159.8', '165.5', '171.3', '199.5']) {
        expect(readTone(hz), isA<ToneUnclear>(), reason: hz);
      }
      // Codes that are well-formed but aren't DCS codes.
      for (final code in ['D001', 'D024', 'D777', 'D100']) {
        expect(readTone(code), isA<ToneUnclear>(), reason: code);
      }
      expect((tone('D754') as Dcs).code, 754);
      expect((tone('D023') as Dcs).code, 23);
    });

    test('is none where the cell says so, not where it is empty', () {
      expect(tone('none'), isA<NoTone>());
      expect(tone('CSQ'), isA<NoTone>());
      expect(tone('Carrier'), isA<NoTone>());
      for (final blank in ['', '-', '—', 'n/a', '?']) {
        expect(
          readTone(blank),
          isA<ToneBlank>(),
          reason: '"$blank" is not saying',
        );
      }
    });

    test('is unclear where it is two, or a word', () {
      expect(readTone('123.0/131.8'), isA<ToneUnclear>());
      expect(readTone('see notes'), isA<ToneUnclear>());
    });
  });

  test('modes: those it knows, and the words it does not', () {
    final read = parseModes('FM, DMR / Fusion  Echolink');
    expect(read.modes, {
      RepeaterMode.fm,
      RepeaterMode.dmr,
      RepeaterMode.fusion,
    });
    expect(read.unknown, ['echolink']);
    expect(parseModes('D-STAR').modes, {RepeaterMode.dstar});
    expect(parseModes('').modes, isEmpty);
  });

  test('status: on the air, off, or not clear', () {
    expect(parseStatus('On-Air'), RepeaterStatus.operational);
    expect(parseStatus('Active'), RepeaterStatus.operational);
    expect(parseStatus('Off the air'), RepeaterStatus.offline);
    expect(parseStatus('Down'), RepeaterStatus.offline);
    expect(parseStatus('Open'), isNull, reason: 'that is about access');
    // The hyphenated forms a real directory uses.
    expect(parseStatus('Temporarily off-the-air'), RepeaterStatus.offline);
    expect(parseStatus('Operational'), RepeaterStatus.operational);
    // A hedge, or a state before or after being on the air, isn't one.
    for (final hedged in [
      'Suspected off-the-air',
      'Proposed',
      'Under construction',
      'De-coordinated',
      'Possibly down',
    ]) {
      expect(parseStatus(hedged), isNull, reason: hedged);
    }
  });

  test('a callsign: the first in a cell', () {
    expect(parseCallsign('w0test'), 'W0TEST');
    expect(parseCallsign('W0TEST (club)'), 'W0TEST');
    expect(parseCallsign('VE3ABC'), 'VE3ABC');
    expect(parseCallsign('4U1ITU'), '4U1ITU');
    expect(parseCallsign('N9AB'), 'N9AB');
    expect(parseCallsign('Mt. Example'), isNull);
    expect(parseCallsign('146.940'), isNull);
  });

  group('a repeater table', () {
    test('is read into repeaters, with what the columns say', () {
      final ledger = Ledger();
      final reading = readRepeaterTable(
        _table(
          [
            'Call',
            'Output',
            'Offset',
            'PL',
            'City',
            'Mode',
            'Color Code',
            'Trustee',
          ],
          [
            [
              'W0TEST',
              '146.940',
              '-',
              '100.0',
              'Exampletown',
              'FM',
              '',
              'A Person',
            ],
            [
              'W0TSB',
              '444.100',
              '+5',
              'D023',
              'Sampleville',
              'FM DMR',
              '1',
              'B Person',
            ],
            ['W0TSC', '147.000', '+0.6', 'none', '', 'FM', '', ''],
          ],
        ),
        page: _page,
        ledger: ledger,
      );
      expect(reading.repeaters, hasLength(3));
      final two = reading.repeaters[1];
      expect(two.callsign, 'W0TSB');
      expect(two.outputHz, 444100000);
      expect(two.inputHz, 449100000);
      expect((two.accessTone as Dcs).code, 23);
      expect(two.location!.city, 'Sampleville');
      expect(two.modes, {RepeaterMode.fm, RepeaterMode.dmr});
      final three = reading.repeaters[2];
      expect(three.inputHz, 147600000);
      expect(three.accessTone, isA<NoTone>());
      expect(three.location, isNull);
      // A sign with no size: the band's standard offset, marked as assumed.
      expect(reading.repeaters[0].inputHz, 146340000);
      expect(reading.repeaters[0].inputAssumed, isTrue);
      expect(two.inputAssumed, isFalse);
      expect(reading.repeaters[0].accessTone, isA<Ctcss>());
    });

    test('puts what it cannot capture in the ledger, without the personal', () {
      final ledger = Ledger();
      readRepeaterTable(
        _table(
          ['Call', 'Output', 'Offset', 'Color Code', 'Trustee', 'Notes'],
          [
            [
              'W0TEST',
              '146.940',
              '-',
              '1',
              'A Person',
              'A long sentence about where this repeater is and what it is for and so on.',
            ],
            [
              'W0TSB',
              '444.100',
              '+5',
              '2',
              'B Person',
              'Another long sentence about this one, with plenty of words in it.',
            ],
          ],
        ),
        page: _page,
        ledger: ledger,
      );
      LedgerEntry find(String kind, String label) =>
          ledger.entries.firstWhere((e) => e.kind == kind && e.label == label);
      expect(find('table-column', 'Color Code').examples, ['1', '2']);
      expect(find('personal-column', 'Trustee').examples, isEmpty);
      expect(find('personal-column', 'Trustee').count, 1);
      expect(find('prose-column', 'Notes').examples, isEmpty);
      expect(find('offset-assumed', 'a sign with no size').count, 1);
      final yaml = ledger.toYaml();
      expect(yaml, isNot(contains('A Person')));
      expect(yaml, isNot(contains('long sentence')));
    });

    test('assumes the standard offset only where none was said', () {
      final ledger = Ledger();
      final reading = readRepeaterTable(
        _table(
          ['Callsign', 'Frequency', 'Shift'],
          [
            ['W0TEST', '146.940', '0.6'],
            ['W0TSB', '146.820', 'Std'],
            ['W0TSC', '146.700', 'huh'],
            ['W0TSD', '146.940', '0.5'],
            ['W0TSE', '146.940', ''],
          ],
        ),
        page: _page,
        ledger: ledger,
      );
      expect(reading.repeaters.map((r) => r.inputHz), [
        146340000, // 0.6 is the band's size: its direction is the plan's
        146220000, // "Std"
        null, // a cell we couldn't read isn't "nothing said"
        null, // a size that isn't the band's: its direction isn't a guess
        146340000, // nothing said at all
      ]);
      expect(ledger.entries.map((e) => e.kind).toSet(), {
        'offset-assumed',
        'offset-unsigned',
        'unparsed-value',
      });
    });

    test('uses an input column over an offset', () {
      final reading = readRepeaterTable(
        _table(
          ['Call', 'Output', 'Input'],
          [
            ['W0TEST', '146.940', '146.400'],
            ['W0TSB', '147.000', 'x'],
          ],
        ),
        page: _page,
        ledger: Ledger(),
      );
      expect(reading.repeaters[0].inputHz, 146400000);
      expect(reading.repeaters[0].inputAssumed, isFalse);
      expect(reading.repeaters[1].inputHz, isNull);
    });

    test('skips a row with no frequency, and keeps one with no callsign '
        'apart', () {
      final reading = readRepeaterTable(
        _table(
          ['Call', 'Output'],
          [
            ['W0TEST', '146.940'],
            ['', '147.000'],
            ['W0TSB', 'tbd'],
            ['W0TSC', ''],
          ],
        ),
        page: _page,
        ledger: Ledger(),
      );
      expect(reading.repeaters.map((r) => r.callsign), ['W0TEST']);
      expect(reading.rowsSkipped, 2);
      // To be placed by what else it says, not dropped.
      expect(reading.unidentified.single.outputHz, 147000000);
      expect(reading.unidentified.single.callsign, isNull);
    });

    test('is not read where there is no frequency column, and says so', () {
      final ledger = Ledger();
      final reading = readRepeaterTable(
        _table(
          ['Officer', 'Role'],
          [
            ['A', 'President'],
            ['B', 'Secretary'],
          ],
        ),
        page: _page,
        ledger: ledger,
      );
      expect(reading.repeaters, isEmpty);
      expect(ledger.entries.single.kind, 'other-table');
      expect(ledger.entries.single.label, 'Officer | Role');
    });

    test('is not read where there is no callsign column, and says so', () {
      final ledger = Ledger();
      final reading = readRepeaterTable(
        _table(
          ['Output', 'Tone'],
          [
            ['146.940', '100.0'],
          ],
        ),
        page: _page,
        ledger: ledger,
      );
      expect(reading.repeaters, isEmpty);
      expect(ledger.entries.single.kind, 'frequency-table-without-callsign');
    });

    test(
      'does not take two headings for one field, or an output tone for ours',
      () {
        final ledger = Ledger();
        final reading = readRepeaterTable(
          _table(
            ['Call', 'Output', 'Input/Output', 'Output Tone'],
            [
              ['W0TEST', '146.940', '146.400', '100.0'],
            ],
          ),
          page: _page,
          ledger: ledger,
        );
        // Not the 146.4 in the column; the standard offset, assumed.
        expect(reading.repeaters.single.inputHz, 146340000);
        expect(reading.repeaters.single.inputAssumed, isTrue);
        expect(reading.repeaters.single.accessTone, isNull);
      },
    );

    test('becomes facts from a page and a time, and nothing else', () {
      final reading = readRepeaterTable(
        _table(
          ['Call', 'Output'],
          [
            ['W0TEST', '146.940'],
          ],
        ),
        page: _page,
        ledger: Ledger(),
      );
      final facts = reading.repeaters.single.toFacts(
        site: 'club.example.org',
        page: _page,
        fetchedAt: DateTime.utc(2026, 10, 11),
      );
      expect(facts.relativePath, 'w0test/146.940/club.example.org.yaml');
      expect(facts.pages.single.url, _page);
      expect(facts.pages.single.excerpt, isNull);
    });
  });

  group('a tone written as a feature code', () {
    final headers = ['Output', 'Callsign', 'Features'];
    Tone? accessOf(String features) {
      final ledger = Ledger();
      final reading = readRepeaterTable(
        _table(headers, [
          ['147.015', 'W0TST', features],
        ]),
        page: _page,
        ledger: ledger,
      );
      return reading.repeaters.single.accessTone;
    }

    test('is the access tone: t, and a figure', () {
      expect((accessOf('o t79.7 e') as Ctcss).hz, 79.7);
      expect((accessOf('o t127.3 (ca) e l') as Ctcss).hz, 127.3);
      expect((accessOf('o t156.7 / P25 NAC 293 e') as Ctcss).hz, 156.7);
      expect((accessOf('ot141.3') as Ctcss).hz, 141.3);
    });

    test('is a DCS code written DCS and three digits', () {
      expect((accessOf('o DCS754 / NXDN l r s') as Dcs).code, 754);
      expect((accessOf('o DCS023') as Dcs).code, 23);
    });

    test('is not taken from what is not one', () {
      expect(accessOf('o DMR(CC1) l'), isNull);
      expect(accessOf('o t99.9 e'), isNull, reason: 'not a standard tone');
      expect(accessOf('o DCS999'), isNull, reason: 'not a DCS code');
      expect(accessOf('o'), isNull, reason: 'open says nothing of a tone');
    });
  });
}
