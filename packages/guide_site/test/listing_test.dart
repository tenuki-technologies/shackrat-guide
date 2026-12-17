import 'package:guide_data/guide_data.dart';
import 'package:guide_site/guide_site.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('an entry', () {
    test('gathers every source for one repeater, by where it is filed', () {
      final listing = Listing([
        said('a.example.org'),
        said('b.example.org'),
        said('a.example.org', outputHz: 444100000),
      ]);
      expect(listing.length, 2);
      expect(listing['w0tst/146.940']!.sources, hasLength(2));
      expect(listing['w0tst/444.100']!.sources, hasLength(1));
      expect(listing.sourceCount, 2);
    });

    test('summarises from the source read most recently', () {
      final entry = Listing([
        said('old.example.org', tone: const Ctcss(100), at: read),
        said(
          'new.example.org',
          tone: const Ctcss(103.5),
          at: read.add(const Duration(days: 1)),
        ),
      ])['w0tst/146.940']!;
      expect(entry.accessTone!.value, isA<Ctcss>());
      expect((entry.accessTone!.value as Ctcss).hz, 103.5);
      expect(entry.accessTone!.source, 'new.example.org');
      expect(entry.accessTone!.disputed, isTrue);
    });

    test('puts a correction before every source, however old', () {
      final entry = Listing([
        said(
          'new.example.org',
          owner: 'Old Club',
          at: read.add(const Duration(days: 30)),
        ),
        said(communitySource, owner: 'New Club', how: EvidenceHow.submitted),
      ])['w0tst/146.940']!;
      expect(entry.sources.first.source, communitySource);
      expect(entry.community, isNotNull);
      expect(entry.owner!.value, 'New Club');
      expect(entry.owner!.source, communitySource);
    });

    test('takes an input a source states over one assumed', () {
      final entry = Listing([
        said(
          'guess.example.org',
          inputHz: 146340000,
          inputAssumed: true,
          at: read.add(const Duration(days: 1)),
        ),
        said('says.example.org', inputHz: 147540000),
      ])['w0tst/146.940']!;
      expect(entry.input!.value, 147540000);
      expect(entry.input!.disputed, isFalse, reason: 'a guess is no dispute');
    });

    test('does not call the same value said twice a dispute', () {
      final entry = Listing([
        said('a.example.org', location: const Location(city: 'Ames')),
        said('b.example.org', location: const Location(city: 'AMES ')),
      ])['w0tst/146.940']!;
      expect(entry.city!.disputed, isFalse);
    });

    test('takes the parts of a place from whichever source gives them', () {
      final entry = Listing([
        said(
          'a.example.org',
          location: const Location(city: 'Ames'),
          at: read.add(const Duration(days: 1)),
        ),
        said('b.example.org', location: const Location(region: 'IA')),
      ])['w0tst/146.940']!;
      expect(entry.city!.value, 'Ames');
      expect(entry.region!.value, 'IA');
    });

    test('files a repeater with no callsign by its square', () {
      final listing = Listing([
        said('a.example.org', callsign: null, grid: 'EN31'),
      ]);
      final entry = listing['_unidentified/en31/146.940']!;
      expect(entry.callsign, isNull);
      expect(entry.grid, 'EN31');
    });
  });

  group('search', () {
    final listing = Listing([
      said(
        'a.example.org',
        location: const Location(city: 'Des Moines', region: 'IA'),
      ),
      said(
        'a.example.org',
        callsign: 'W0ABC',
        outputHz: 444100000,
        owner: 'Ames Radio Club',
      ),
      said(
        'a.example.org',
        callsign: 'KD0XYZ',
        outputHz: 147015000,
        location: const Location(city: 'Ames', region: 'IA'),
      ),
    ]);
    List<String> calls(String q) => [
      for (final e in listing.search(q)) e.callsign!,
    ];

    test('finds a frequency, written however it is', () {
      expect(calls('146.94'), ['W0TST']);
      expect(calls('146.940'), ['W0TST']);
      expect(calls('444'), ['W0ABC']);
      expect(calls('147.0'), ['KD0XYZ']);
    });

    test('finds a callsign, or the start of one', () {
      expect(calls('w0'), ['W0ABC', 'W0TST']);
      expect(calls('KD0XYZ'), ['KD0XYZ']);
    });

    test('takes two letters as a state, not a prefix', () {
      expect(calls('IA'), ['KD0XYZ', 'W0TST']);
    });

    test('finds a place or a club, every word of it', () {
      expect(calls('des moines'), ['W0TST']);
      expect(calls('ames'), ['KD0XYZ', 'W0ABC']);
      expect(calls('ames club'), ['W0ABC']);
    });

    test('finds nothing for nothing', () {
      expect(listing.search('  '), isEmpty);
    });
  });
}
