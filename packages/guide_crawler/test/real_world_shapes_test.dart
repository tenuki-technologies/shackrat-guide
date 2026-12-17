import 'package:guide_crawler/guide_crawler.dart';
import 'package:guide_data/guide_data.dart';
import 'package:test/test.dart';

/// What the first scan across the country showed the table reader missing,
/// each as a small invented table of the same shape.
final _page = Uri.parse('https://club.example.org/repeaters');

TableReading _read(
  List<String> headers,
  List<List<String>> rows, [
  Ledger? ledger,
]) => readRepeaterTable(
  TableData(headers, rows),
  page: _page,
  ledger: ledger ?? Ledger(),
);

void main() {
  group('a sign after the frequency', () {
    test('may stand in brackets: 145.27 (-)', () {
      expect(parseMegahertz('145.27 (-)')!.sign, -1);
      expect(parseMegahertz('145.27 (-)')!.hz, 145270000);
      expect(parseMegahertz('52.62(+)')!.sign, 1);
      expect(parseMegahertz('147.015 ( + )')!.sign, 1);
      expect(findMegahertz('145.27 (+) W0TEST')!.sign, 1);
      expect(parseMegahertz('145.27 (x)'), isNull);
    });

    test('is the standard offset in that direction, and marked so', () {
      final ledger = Ledger();
      final reading = _read(
        ['Call', 'Output'],
        [
          ['W0TEST', '145.27 (-)'],
          ['W0TSA', '52.62 (+)'],
        ],
        ledger,
      );
      expect(reading.repeaters.map((r) => r.outputHz), [145270000, 52620000]);
      // 2 m is 600 kHz; 6 m at 52 MHz is 500 kHz, and the sign given is the
      // one believed.
      expect(reading.repeaters.map((r) => r.inputHz), [144670000, 53120000]);
      expect(reading.repeaters.every((r) => r.inputAssumed), isTrue);
      expect(ledger.entries.single.kind, 'offset-assumed');
      expect(ledger.entries.single.count, 2);
    });
  });

  group('an access column', () {
    test('is the tone, however it is written', () {
      final reading = _read(
        ['Call', 'Output', 'Access'],
        [
          ['W0TEST', '146.940', '100 pl'],
          ['W0TSA', '147.000', '127.3'],
          ['W0TSB', '147.060', '136.5 Hz'],
          ['W0TSC', '147.120', 'O'],
        ],
      );
      expect((reading.repeaters[0].accessTone as Ctcss).hz, 100.0);
      expect((reading.repeaters[1].accessTone as Ctcss).hz, 127.3);
      expect((reading.repeaters[2].accessTone as Ctcss).hz, 136.5);
      expect(reading.repeaters[3].accessTone, isA<NoTone>(), reason: 'open');
    });

    test('is the same under its short headings', () {
      for (final heading in ['ACCESS', 'ACC', 'Ac', 'Rx Tone', 'Input Tone']) {
        final reading = _read(
          ['Call', 'Output', heading],
          [
            ['W0TEST', '146.940', '100.0'],
            ['W0TSA', '147.000', '88.5'],
          ],
        );
        expect(
          (reading.repeaters[0].accessTone as Ctcss).hz,
          100.0,
          reason: heading,
        );
      }
    });

    test('is not the output tone, which a radio doesn\'t send', () {
      for (final heading in ['Tx Tone', 'Output Tone', 'Downlink PL']) {
        final reading = _read(
          ['Call', 'Output', heading],
          [
            ['W0TEST', '146.940', '100.0'],
            ['W0TSA', '147.000', '88.5'],
          ],
        );
        expect(reading.repeaters[0].accessTone, isNull, reason: heading);
      }
    });

    test('leaves a color code unread, and says so', () {
      final ledger = Ledger();
      final reading = _read(
        ['Call', 'Output', 'Access'],
        [
          ['W0TEST', '444.100', 'DMR CC 3'],
          ['W0TSA', '444.200', 'CC1'],
        ],
        ledger,
      );
      expect(reading.repeaters.map((r) => r.accessTone), [null, null]);
      final entry = ledger.entries.firstWhere(
        (e) => e.kind == 'unparsed-value' && e.label == 'tone',
      );
      expect(entry.count, 2);
      expect(entry.examples, ['DMR CC 3', 'CC1']);
    });

    test('does not take a tone that is not a standard one', () {
      final reading = _read(
        ['Call', 'Output', 'Access'],
        [
          ['W0TEST', '146.940', '103.8'],
          ['W0TSA', '147.000', '103.5'],
        ],
      );
      expect(reading.repeaters[0].accessTone, isNull);
      expect((reading.repeaters[1].accessTone as Ctcss).hz, 103.5);
    });
  });

  group('Rx and Tx frequency', () {
    test('are the repeater\'s own: it receives on its input', () {
      final reading = _read(
        ['Tx Freq', 'Rx Freq', 'Nearest City', 'Repeater Callsign'],
        [
          ['29.6800', '29.5800', 'Portland', 'W0TEST'],
          ['52.8300', '51.1300', 'Newberg', 'W0TSA'],
        ],
      );
      expect(reading.repeaters.map((r) => (r.outputHz, r.inputHz)), [
        (29680000, 29580000),
        (52830000, 51130000),
      ]);
      expect(reading.repeaters.first.location!.city, 'Portland');
    });

    test('are not taken from a "receive band" column', () {
      final ledger = Ledger();
      final reading = _read(
        ['Call', 'Output', 'Receive Band'],
        [
          ['W0TEST', '146.940', '2 M'],
          ['W0TSA', '147.000', '2 M'],
        ],
        ledger,
      );
      // Not an input; the standard offset, in the band plan's direction.
      expect(reading.repeaters.map((r) => r.inputHz), [146340000, 147600000]);
      expect(ledger.entries.any((e) => e.label == 'Receive Band'), isTrue);
    });
  });

  group('a column of signs headed "Input"', () {
    test('is the direction of the offset, not an input frequency', () {
      final ledger = Ledger();
      final reading = _read(
        ['Call', 'Output', 'Input'],
        [
          ['W0TEST', '146.940', '-'],
          ['W0TSA', '147.000', '+'],
          ['W0TSB', '147.060', '+'],
        ],
        ledger,
      );
      expect(reading.repeaters.map((r) => r.inputHz), [
        146340000,
        147600000,
        147660000,
      ]);
      expect(
        ledger.entries.any((e) => e.label == 'input frequency'),
        isFalse,
        reason: 'the signs are not unreadable frequencies',
      );
      expect(
        ledger.entries.firstWhere((e) => e.kind == 'offset-assumed').count,
        3,
      );
    });

    test('is still the input where it holds frequencies', () {
      final reading = _read(
        ['Call', 'Output', 'Input'],
        [
          ['W0TEST', '146.940', '146.340'],
          ['W0TSA', '147.000', '147.600'],
        ],
      );
      expect(reading.repeaters.map((r) => r.inputHz), [146340000, 147600000]);
    });
  });

  group('links to the same page in another order', () {
    final here = Uri.parse('https://club.example.org/list');
    ParsedPage page(String links) => ParsedPage('<body>$links</body>', here);

    test('are not followed once the page has been read', () {
      final links = page(
        '<a href="/list?grid-column=Call&grid-dir=0">Repeater list</a>'
        '<a href="/list?sort=freq">Repeater list by frequency</a>',
      );
      final found = listingCandidates(
        links,
        sites: {'club.example.org'},
        seen: {'https://club.example.org/list'},
      );
      expect(found, isEmpty);
    });

    test('are followed where nothing of that page has been read', () {
      final links = page('<a href="/other?sort=freq">Repeater list</a>');
      expect(
        listingCandidates(links, sites: {'club.example.org'}, seen: {}),
        hasLength(1),
      );
    });

    test('are not mistaken for pages of a list', () {
      final links = page('<a href="/list?page=2">Repeater list, next</a>');
      final found = listingCandidates(
        links,
        sites: {'club.example.org'},
        seen: {'https://club.example.org/list'},
      );
      expect(found.single.url.query, 'page=2');
    });
  });
}
