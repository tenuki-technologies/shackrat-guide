import 'dart:io';

import 'package:guide_crawler/guide_crawler.dart';
import 'package:test/test.dart';

/// Invented clubs, for tests only.
Club _club({
  String name = 'Example Radio Club',
  String callsign = 'W0EXA',
  String website = 'https://club.example.org/',
  String? city = 'Exampletown',
}) => Club(
  name: name,
  callsign: callsign,
  website: Uri.parse(website),
  city: city,
  region: 'IN',
  country: 'US',
  found: Found(via: 'fcc-uls', on: DateTime.utc(2026, 10, 11), detail: 'test'),
);

void main() {
  group('a club', () {
    test('has its callsign in upper case', () {
      expect(_club(callsign: ' w0exa ').callsign, 'W0EXA');
    });

    test('needs a name, a callsign and a web address', () {
      expect(() => _club(name: ' '), throwsFormatException);
      expect(() => _club(callsign: ''), throwsFormatException);
      expect(() => _club(callsign: 'WWWW'), throwsFormatException);
      expect(() => _club(callsign: '1234'), throwsFormatException);
      expect(() => _club(callsign: 'W0 EXA'), throwsFormatException);
      expect(() => _club(website: 'club.example.org'), throwsFormatException);
      expect(
        () => _club(website: 'ftp://club.example.org/'),
        throwsFormatException,
      );
      expect(() => _club(website: 'https:///nohost'), throwsFormatException);
    });

    test('says how it was found', () {
      expect(
        () => Club(
          name: 'x',
          callsign: 'W0EXA',
          website: Uri.parse('https://a.example/'),
          found: Found(via: ' ', on: DateTime.utc(2026)),
        ),
        throwsFormatException,
      );
    });
  });

  group('the clubs file', () {
    test('is read back as it was written', () {
      final text = encodeClubs([
        _club(),
        _club(name: 'Another "Quoted" Club: 73', callsign: 'K9ANO', city: null),
      ]);
      final back = parseClubs(text);
      expect(back.map((c) => c.callsign), ['K9ANO', 'W0EXA']);
      expect(back.first.name, 'Another "Quoted" Club: 73');
      expect(back.first.city, isNull);
      expect(back.last.website, Uri.parse('https://club.example.org/'));
      expect(back.last.found.on, DateTime.utc(2026, 10, 11));
      expect(back.last.found.detail, 'test');
      expect(encodeClubs(back), text);
    });

    test('is sorted, so running a finder again changes only what is new', () {
      final a = encodeClubs([_club(callsign: 'W0EXB'), _club()]);
      final b = encodeClubs([_club(), _club(callsign: 'W0EXB')]);
      expect(a, b);
    });

    test('keeps a name that looks like a number or a date as text', () {
      final back = parseClubs(encodeClubs([_club(name: '2026-10-11')]));
      expect(back.single.name, '2026-10-11');
    });

    test('empty is no clubs', () {
      expect(parseClubs('clubs: []\n'), isEmpty);
      expect(parseClubs(encodeClubs(const [])), isEmpty);
    });

    test('names the club that is wrong', () {
      expect(
        () => parseClubs(
          'clubs:\n'
          '  - name: "Bad Club"\n'
          '    callsign: "W0EXA"\n'
          '    found: {via: "owner", on: "2026-10-11"}\n',
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            allOf(contains('website'), contains('Bad Club')),
          ),
        ),
      );
      expect(
        () => parseClubs(
          'clubs:\n'
          '  - {name: "No Found", callsign: "W0EXA", website: "https://a.example/"}\n',
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('No Found'),
          ),
        ),
      );
    });
  });

  test('the clubs in the repository read', () {
    final clubs = ClubTree(Directory('../../sources/clubs')).readAll();
    final policy = SourcePolicy.parse(
      File('../../sources/blocked.yaml').readAsStringSync(),
    );
    // Whatever is in it, none of it is somewhere we never read.
    for (final club in clubs) {
      expect(policy.allows(club.website), isTrue, reason: club.name);
    }
  });
}
