import 'dart:convert';

import 'package:guide_data/guide_data.dart';
import 'package:test/test.dart';

/// An invented repeater, for tests only: it isn't from any source.
Repeater _sample({
  String id = 'test-1',
  Map<String, List<Evidence>>? evidence,
}) {
  final page = Evidence(
    url: Uri.parse('https://club.example.org/repeaters'),
    retrievedAt: DateTime.utc(2026, 10, 11, 12),
    excerpt: 'W0TEST 146.940 -  PL 100.0  Exampletown',
  );
  return Repeater(
    id: id,
    callsign: 'W0TEST',
    outputHz: 146940000,
    inputHz: 146340000,
    modes: {RepeaterMode.fm, RepeaterMode.dmr},
    accessTone: const Ctcss(100.0),
    location: const Location(city: 'Exampletown', region: 'IN', country: 'US'),
    status: RepeaterStatus.operational,
    owner: 'Example Radio Club',
    evidence:
        evidence ??
        {
          for (final fact in [
            'callsign',
            'outputHz',
            'inputHz',
            'modes',
            'accessTone',
            'location',
            'status',
            'owner',
          ])
            fact: [page],
        },
  );
}

void main() {
  group('a repeater', () {
    test('has an offset from its output and input', () {
      expect(_sample().offsetHz, -600000);
    });

    test('with evidence for everything it states is traced', () {
      expect(_sample().untracedFacts, isEmpty);
    });

    test('says which of its facts nothing shows the source of', () {
      final repeater = _sample(
        evidence: {
          'callsign': _sample().evidence['callsign']!,
          'outputHz': const [],
        },
      );
      expect(repeater.untracedFacts, {
        'outputHz',
        'inputHz',
        'modes',
        'accessTone',
        'location',
        'status',
        'owner',
      });
    });

    test('is not asked for facts it does not make', () {
      const bare = Repeater(
        id: 'x',
        callsign: 'W0TEST',
        outputHz: 146940000,
        inputHz: 146340000,
        modes: {RepeaterMode.fm},
      );
      expect(bare.facts, {'callsign', 'outputHz', 'inputHz', 'modes'});
    });
  });

  group('the published file', () {
    test('is read back as it was written', () {
      final text = encodeDirectory([_sample()]);
      expect(encodeDirectory(decodeDirectory(text)), text);
      final back = decodeDirectory(text).single;
      expect(back.callsign, 'W0TEST');
      expect(back.modes, {RepeaterMode.fm, RepeaterMode.dmr});
      expect((back.accessTone as Ctcss).hz, 100.0);
      expect(back.location!.city, 'Exampletown');
      expect(back.evidence['outputHz']!.single.url.host, 'club.example.org');
      expect(
        back.evidence['outputHz']!.single.retrievedAt,
        DateTime.utc(2026, 10, 11, 12),
      );
      expect(back.untracedFacts, isEmpty);
    });

    test('never carries the words quoted from a page', () {
      final text = encodeDirectory([_sample()]);
      expect(text, isNot(contains('excerpt')));
      expect(text, isNot(contains('146.940 -')));
      expect(text, isNot(contains('Exampletown  ')));
      expect(
        decodeDirectory(text).single.evidence['callsign']!.single.excerpt,
        isNull,
      );
    });

    test('the crawler can keep them in its own records, by asking', () {
      final page = _sample().evidence['callsign']!.single;
      expect(page.excerpt, isNotNull);
      expect(page.toJson(), isNot(contains('excerpt')));
      final kept = page.toJson(withExcerpt: true);
      expect(kept['excerpt'], page.excerpt);
      expect(Evidence.fromJson(kept).excerpt, page.excerpt);
    });

    test('is sorted by id, so a reshuffle is not a change', () {
      final a = encodeDirectory([_sample(id: 'b'), _sample(id: 'a')]);
      final b = encodeDirectory([_sample(id: 'a'), _sample(id: 'b')]);
      expect(a, b);
      expect([for (final r in decodeDirectory(a)) r.id], ['a', 'b']);
    });

    test('carries a tone of each kind', () {
      for (final tone in [const NoTone(), const Ctcss(88.5), const Dcs(23)]) {
        final json =
            jsonDecode(jsonEncode(tone.toJson())) as Map<String, dynamic>;
        expect(Tone.fromJson(json).runtimeType, tone.runtimeType);
      }
    });

    test('names a file that is not one', () {
      expect(() => decodeDirectory('[]'), throwsFormatException);
      expect(() => decodeDirectory('not json'), throwsFormatException);
    });

    test('refuses a layout it does not know', () {
      expect(
        () => decodeDirectory('{"schema": 2, "repeaters": []}'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('2'),
          ),
        ),
      );
    });

    test('names what is wrong with a repeater', () {
      String edit(void Function(Map<String, dynamic>) change) {
        final file =
            jsonDecode(encodeDirectory([_sample()])) as Map<String, dynamic>;
        change((file['repeaters'] as List).single as Map<String, dynamic>);
        return jsonEncode(file);
      }

      expect(
        () => decodeDirectory(edit((r) => r['outputHz'] = '146.94')),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('outputHz'),
          ),
        ),
      );
      expect(
        () => decodeDirectory(edit((r) => r['modes'] = ['morse'])),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('morse'),
          ),
        ),
      );
      expect(
        () => decodeDirectory(edit((r) => r.remove('callsign'))),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('callsign'),
          ),
        ),
      );
      expect(
        () => decodeDirectory(
          edit(
            (r) => r['evidence'] = {
              'callsign': [
                {'url': 'not a url'},
              ],
            },
          ),
        ),
        throwsFormatException,
      );
    });
  });
}
