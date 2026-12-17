import 'dart:io';

import 'package:guide_crawler/guide_crawler.dart';
import 'package:guide_data/facts_tree.dart';
import 'package:guide_data/guide_data.dart';
import 'package:test/test.dart';

/// A Gazetteer file as the Census writes one, for invented places in real
/// squares.
const _gazetteer = [
  'USPS\tGEOID\tANSICODE\tNAME\tLSAD\tFUNCSTAT\tALAND\tAWATER\tALAND_SQMI\t'
      'AWATER_SQMI\tINTPTLAT\tINTPTLONG',
  'VA\t1\t1\tExampleburg city\t25\tA\t1\t1\t1\t1\t38.30\t-77.47', // FM18
  'VA\t2\t2\tSampleton town\t43\tA\t1\t1\t1\t1\t38.70\t-77.10', // FM18
  'VA\t3\t3\tFarville CDP\t57\tS\t1\t1\t1\t1\t37.20\t-80.40', // EM97
  'VA\t4\t4\tSt. Testville city\t25\tA\t1\t1\t1\t1\t38.10\t-78.90', // FM08
  // A name two places share, squares apart.
  'VA\t5\t5\tTwinham CDP\t57\tS\t1\t1\t1\t1\t38.30\t-77.47',
  'VA\t6\t6\tTwinham town\t43\tA\t1\t1\t1\t1\t36.70\t-82.10',
];

Evidence _at(String url) =>
    Evidence(url: Uri.parse(url), retrievedAt: DateTime.utc(2026, 10, 16));

/// A repeater a council lists by callsign.
SourceFacts _known(
  String callsign, {
  String source = 'council.example',
  int outputHz = 146940000,
  Tone? tone = const Ctcss(79.7),
  String city = 'Exampleburg',
  String region = 'VA',
  int? inputHz,
}) => SourceFacts(
  source: source,
  callsign: callsign,
  outputHz: outputHz,
  pages: [_at('https://$source/list')],
  accessTone: tone,
  inputHz: inputHz,
  location: Location(city: city, region: region),
);

void main() {
  final gazetteer = Gazetteer.fromLines(_gazetteer);

  group('the gazetteer', () {
    test('finds a place by its name, without the Census word for its kind', () {
      expect(gazetteer.square('Exampleburg', 'VA'), 'FM18');
      expect(gazetteer.square('exampleburg', 'va'), 'FM18');
      expect(gazetteer.square('Sampleton', 'VA'), 'FM18');
      expect(gazetteer.square('Exampleburg', 'MD'), isNull);
    });

    test('reads St. and Saint, and Mt. and Mount, alike', () {
      expect(gazetteer.square('Saint Testville', 'VA'), 'FM08');
      expect(gazetteer.square('St Testville', 'VA'), 'FM08');
      expect(comparablePlace('Mt. Airy'), comparablePlace('Mount Airy'));
    });

    test('says nothing of a name two places share, squares apart', () {
      expect(gazetteer.square('Twinham', 'VA'), isNull);
    });

    test('takes a place before a township of the same name', () {
      final both = Gazetteer.fromLines(
        [_gazetteer.first, 'NE	1	1	Lincoln city	25	A	1	1	1	1	40.81	-96.68'],
        subdivisions: [
          'USPS	GEOID	ANSICODE	NAME	FUNCSTAT	ALAND	AWATER	'
              'ALAND_SQMI	AWATER_SQMI	INTPTLAT	INTPTLONG',
          'NE	2	2	Lincoln township	A	1	1	1	1	42.10	-102.40',
          'NE	3	3	Lincoln precinct	A	1	1	1	1	40.30	-99.10',
          'VT	4	4	Norwich town	A	1	1	1	1	43.73	-72.31',
        ],
      );
      expect(both.square('Lincoln', 'NE'), 'EN10');
      expect(
        both.square('Norwich', 'VT'),
        'FN33',
        reason: 'a New England town is a subdivision, not a place',
      );
    });

    test('reads a name without its accents', () {
      expect(comparablePlace('Cañon City'), 'canon city');
      final g = Gazetteer.fromLines([
        _gazetteer.first,
        'CO	1	1	Cañon City city	25	A	1	1	1	1	38.44	-105.24',
      ]);
      expect(g.square('CANON CITY', 'CO'), 'DM78');
    });

    test('reads a file with its columns separated by |, as in 2025', () {
      final g = Gazetteer.fromLines([
        'USPS|GEOID|GEOIDFQ|ANSICODE|NAME|LSAD|FUNCSTAT|ALAND|AWATER|'
            'ALAND_SQMI|AWATER_SQMI|INTPTLAT|INTPTLONG',
        'VA|1|1|1|Exampleburg city|25|A|1|1|1|1|38.30|-77.47',
      ]);
      expect(g.square('Exampleburg', 'VA'), 'FM18');
    });

    group('a name written differently', () {
      final g = Gazetteer.fromLines(
        [
          _gazetteer.first,
          'VA\t1\t1\tGreenwell Springs CDP\t57\tS\t1\t1\t1\t1\t38.30\t-77.47',
          'VA\t2\t2\tNorth Testford town\t43\tA\t1\t1\t1\t1\t38.10\t-78.90',
          'VA\t3\t3\tInternational Mills city\t25\tA\t1\t1\t1\t1\t37.20\t-80.40',
          'VA\t4\t4\tDeMoville town\t43\tA\t1\t1\t1\t1\t38.30\t-77.47',
          'VA\t5\t5\tCastle Rook CDP\t57\tS\t1\t1\t1\t1\t37.20\t-80.40',
          'VA\t6\t6\tFayburg-Wexton urban county\t1\tA\t1\t1\t1\t1\t38.10\t-78.90',
          'VA\t7\t7\tBoxton City city\t25\tA\t1\t1\t1\t1\t37.20\t-80.40',
          'VA\t8\t8\tSpellingham city\t25\tA\t1\t1\t1\t1\t38.70\t-77.10',
          'VA\t9\t9\tKelmarsh CDP\t57\tS\t1\t1\t1\t1\t37.20\t-80.40',
          'VA\t10\t10\tKelmarch CDP\t57\tS\t1\t1\t1\t1\t38.10\t-78.90',
          'VA\t11\t11\tBriar town\t43\tA\t1\t1\t1\t1\t38.30\t-77.47',
          'VA\t12\t12\tWest Hollin CDP\t57\tS\t1\t1\t1\t1\t36.70\t-82.10',
          'VA\t13\t13\tLower Hollin CDP\t57\tS\t1\t1\t1\t1\t38.30\t-77.47',
        ],
        subdivisions: [
          'USPS\tGEOID\tANSICODE\tNAME\tFUNCSTAT\tALAND\tAWATER\t'
              'ALAND_SQMI\tAWATER_SQMI\tINTPTLAT\tINTPTLONG',
          'VA\t1\t1\tQuillborough town\tA\t1\t1\t1\t1\t38.10\t-78.90',
        ],
      );

      test('with its short forms written out', () {
        expect(g.square('GREENWELL SPRGS', 'VA'), 'FM18');
        expect(g.square('N. Testford', 'VA'), 'FM08');
        expect(g.square('INT MILLS', 'VA'), 'EM97');
        expect(comparablePlace('Caballo Mtn'), 'caballo mountain');
        expect(comparablePlace('Hayden Pk'), 'hayden peak');
      });

      test('with its words run together or apart', () {
        expect(g.square('De Moville', 'VA'), 'FM18');
        expect(g.square('CASTLEROOK', 'VA'), 'EM97');
      });

      test('as the shorter name the Census writes in full', () {
        expect(g.square('FAYBURG', 'VA'), 'FM08');
        expect(g.square('Boxton', 'VA'), 'EM97');
        expect(g.square('Quillboro', 'VA'), 'FM08');
      });

      test('with one letter wrong, or two swapped', () {
        expect(g.square('Spelingham', 'VA'), 'FM18');
        expect(g.square('SPELLINGHAN', 'VA'), 'FM18');
        expect(g.square('Sepllingham', 'VA'), 'FM18');
      });

      test('but not two letters wrong, or a short name one wrong', () {
        expect(g.square('Spelinghan', 'VA'), isNull);
        expect(g.square('Briaa', 'VA'), isNull);
      });

      test('but not one letter from two places, squares apart', () {
        expect(g.square('Kelmarsh', 'VA'), 'EM97', reason: 'exact first');
        expect(g.square('Kelmarth', 'VA'), isNull);
      });

      test('as each part of "A/B", when the parts agree', () {
        expect(g.square('BOXTON/Castle Rook', 'VA'), 'EM97');
        expect(g.square('Hilltop Mtn/Boxton', 'VA'), 'EM97');
        expect(g.square('Boxton/Briar', 'VA'), isNull);
        expect(g.square('/', 'VA'), isNull);
      });

      test('but only in its own state', () {
        expect(g.square('GREENWELL SPRGS', 'MD'), isNull);
        expect(g.square('Spelingham', 'MD'), isNull);
      });

      test('with a compass point only as its first word', () {
        expect(comparablePlace('N Coventry'), 'north coventry');
        expect(comparablePlace('Route N'), 'route n');
        expect(comparablePlace('N'), 'n');
      });
    });

    group('the USGS\'s features', () {
      const header =
          '﻿feature_id|feature_name|feature_class|state_name|'
          'state_numeric|county_name|county_numeric|map_name|date_created|'
          'date_edited|bgn_type|bgn_authority|bgn_date|prim_lat_dms|'
          'prim_long_dms|prim_lat_dec|prim_long_dec|source_lat_dms|'
          'source_long_dms|source_lat_dec|source_long_dec|feature_code';
      String feature(String name, String kind, String state, String at) =>
          '1|$name|$kind|$state|51|C|1|M||||||||$at||||||1';
      final g = Gazetteer.fromLines(
        _gazetteer,
        features: [
          header,
          feature('Hilltop Mountain', 'Summit', 'Virginia', '37.20|-80.40'),
          feature('Bramble', 'Populated Place', 'Virginia', '38.10|-78.90'),
          feature('Exampleburg', 'Summit', 'Virginia', '36.70|-82.10'),
          feature('Long Run', 'Stream', 'Virginia', '38.10|-78.90'),
          feature('Twin Knob', 'Summit', 'Virginia', '38.10|-78.90'),
          feature('Caballo Mountain', 'Summit', 'Virginia', '38.10|-78.90'),
          feature('Caballo Mountains', 'Range', 'Virginia', '36.70|-82.10'),
          feature('Brindle Mountains', 'Range', 'Virginia', '36.70|-82.10'),
          feature('Twin Knob', 'Summit', 'Virginia', '36.70|-82.10'),
          feature('North Rock', 'Summit', 'Ontario', '44.50|-79.10'),
          feature('Nowhere Peak', 'Summit', 'Virginia', '0|0'),
          feature(
            'Saipan Peak',
            'Summit',
            'Commonwealth of the Northern Mariana Islands',
            '15.18|145.75',
          ),
        ],
      );

      test('place a peak, or a village the Census has no place for', () {
        expect(g.square('HILLTOP MTN', 'VA'), 'EM97');
        expect(g.square('Bramble', 'VA'), 'FM08');
        expect(g.square('Saipan Pk', 'MP'), 'QK25');
        expect(g.length, greaterThan(_gazetteer.length));
      });

      test('come after the Census, which names the town', () {
        expect(g.square('Exampleburg', 'VA'), 'FM18');
        expect(
          g.square('Exampleburgh', 'VA'),
          'FM18',
          reason: 'one letter from the Census\'s, before USGS exactly',
        );
      });

      test('but not a stream, a name in two squares, a province, or no '
          'place at all', () {
        expect(g.square('Long Run', 'VA'), isNull);
        expect(g.square('Twin Knob', 'VA'), isNull);
        expect(g.square('North Rock', 'VA'), isNull);
        expect(g.square('Nowhere Peak', 'VA'), isNull);
      });

      test('take a mountain and mountains of one name as one, and so as '
          'nothing when they are squares apart', () {
        expect(g.square('CABALLO MTN', 'VA'), isNull);
        expect(g.square('Caballo Mountain', 'VA'), isNull);
        expect(g.square('Brindle Mtn', 'VA'), 'EM86');
        expect(g.square('Brindle Mountain', 'VA'), 'EM86');
      });

      test('are known by their header, in a directory', () {
        final dir = Directory.systemTemp.createTempSync('gazetteer');
        addTearDown(() => dir.deleteSync(recursive: true));
        File('${dir.path}/DomesticNames_National.txt').writeAsStringSync(
          [
            header,
            feature('Bramble', 'Populated Place', 'Virginia', '38.10|-78.90'),
          ].join('\n'),
        );
        expect(Gazetteer.load(dir).square('Bramble', 'VA'), 'FM08');
      });
    });

    test('knows a state by its name or its code', () {
      expect(usStateCode('Virginia'), 'VA');
      expect(usStateCode('va'), 'VA');
      expect(usStateCode('West Virginia'), 'WV');
      expect(usStateCode('Washington, DC'), 'DC');
      expect(usStateCode('Ontario'), isNull);
      expect(usStateCode('XX'), isNull);
    });
  });

  group('placing a repeater with no callsign', () {
    late Placer placer;
    setUp(() => placer = Placer(gazetteer: gazetteer));

    Placement place({
      String source = 'list.example',
      int outputHz = 146940000,
      Tone? tone = const Ctcss(79.7),
      String? city = 'Exampleburg',
      String page = 'https://list.example/search?state=Virginia',
      int? inputHz,
    }) => placer.place(
      source: source,
      outputHz: outputHz,
      tone: tone,
      inputHz: inputHz,
      location: city == null ? null : Location(city: city),
      pages: [_at(page)],
    );

    test('matches the one repeater on its output, in its city and state', () {
      placer.know(_known('W4TST'));
      final placement = place();
      expect(placement.callsign, 'W4TST');
      expect(placement.from, ['council.example']);
      expect(placement.square, 'FM18');
    });

    test('takes the state from the page address, or the source', () {
      placer.know(_known('W4TST'));
      expect(place(page: 'https://list.example/all').matched, isFalse);

      final bySource = Placer(
        gazetteer: gazetteer,
        sourceRegions: {'list.example': 'Virginia'},
      )..know(_known('W4TST'));
      expect(
        bySource
            .place(
              source: 'list.example',
              outputHz: 146940000,
              location: const Location(city: 'Exampleburg'),
              pages: [_at('https://list.example/all')],
            )
            .callsign,
        'W4TST',
      );
    });

    test('not one on another output, or in another state', () {
      placer
        ..know(_known('W4TST', outputHz: 146955000))
        ..know(_known('W3TST', region: 'MD'));
      expect(place().matched, isFalse);
      expect(place().square, 'FM18', reason: 'filed under its square');
    });

    test('not one whose tone, or input said outright, is another', () {
      placer.know(_known('W4TST', tone: const Ctcss(100.0)));
      expect(place().matched, isFalse);

      final byInput = Placer(gazetteer: gazetteer)
        ..know(_known('W4TST', inputHz: 146340000));
      expect(
        byInput
            .place(
              source: 'list.example',
              outputHz: 146940000,
              inputHz: 147540000,
              location: const Location(city: 'Exampleburg', region: 'VA'),
              pages: [_at('https://list.example/')],
            )
            .matched,
        isFalse,
      );
    });

    test('takes a tone one side does not give as no disagreement', () {
      placer.know(_known('W4TST', tone: null));
      expect(place().callsign, 'W4TST');
    });

    test('in another city in the square only with the same tone', () {
      placer.know(_known('W4TST', city: 'Sampleton'));
      expect(place().callsign, 'W4TST', reason: 'FM18, both 79.7');
      expect(place(tone: null).matched, isFalse, reason: 'no tone to agree');
    });

    test('none where two could be it, and says which', () {
      placer
        ..know(_known('W4TST'))
        ..know(_known('W4TSB', source: 'other.example'));
      final placement = place();
      expect(placement.matched, isFalse);
      expect(placement.ambiguous, ['W4TSB', 'W4TST']);
      expect(placement.square, 'FM18');
    });

    test("is one callsign from two sources, and says both", () {
      placer
        ..know(_known('W4TST'))
        ..know(_known('W4TST', source: 'other.example'));
      expect(place().from, ['council.example', 'other.example']);
    });

    test('not to its own source, nor to a callsign we inferred', () {
      placer.know(_known('W4TST', source: 'list.example'));
      expect(place().matched, isFalse);
      placer.know(
        SourceFacts(
          source: 'third.example',
          grid: 'FM18',
          outputHz: 146940000,
          pages: [_at('https://third.example/')],
          location: const Location(city: 'Exampleburg', region: 'VA'),
        ).filed(callsign: 'W4TSB', callsignFrom: ['somewhere.example']),
      );
      expect(place().matched, isFalse);
    });

    test('has no square where the city is not in the gazetteer', () {
      final placement = place(city: 'Nowhere Special');
      expect(placement.placed, isFalse);
      expect(place(city: null).placed, isFalse);
    });

    test('takes the square from coordinates where it has them', () {
      final placement = placer.place(
        source: 'list.example',
        outputHz: 146940000,
        location: const Location(latitude: 37.2, longitude: -80.4),
        pages: [_at('https://list.example/')],
      );
      expect(placement.square, 'EM97');
    });
  });

  group('writing and placing again', () {
    late Directory dir;
    late FactsTree tree;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('placement');
      tree = FactsTree(dir);
    });
    tearDown(() => dir.deleteSync(recursive: true));

    final page = _at('https://list.example/search?state=Virginia');
    RepeaterRow unnamed() => RepeaterRow(outputHz: 146940000)
      ..accessTone = const Ctcss(79.7)
      ..location = const Location(city: 'Exampleburg');

    test('files a row with nothing to match under its square', () {
      final ledger = Ledger();
      final tally = writeRows(
        tree,
        'list.example',
        [
          (unnamed(), [page]),
        ],
        placer: Placer(gazetteer: gazetteer),
        ledger: ledger,
      );
      expect(tally.unidentified, 1);
      final facts = tree.readAll().single;
      expect(facts.callsign, isNull);
      expect(facts.grid, 'FM18');
      expect(
        facts.relativePath,
        '_unidentified/fm18/146.940/list.example.yaml',
      );
    });

    test('files it under a callsign it matches, and says whose', () {
      tree.write(_known('W4TST'));
      final placer = Placer(gazetteer: gazetteer);
      tree.readAll().forEach(placer.know);

      final tally = writeRows(
        tree,
        'list.example',
        [
          (unnamed(), [page]),
        ],
        placer: placer,
        ledger: Ledger(),
      );

      expect(tally.inferred, 1);
      final mine = tree.readAll().singleWhere(
        (f) => f.source == 'list.example',
      );
      expect(mine.relativePath, 'w4tst/146.940/list.example.yaml');
      expect(mine.callsignFrom, ['council.example']);
    });

    test('keeps when it was first seen under its square, read again under '
        'a callsign', () {
      writeRows(
        tree,
        'list.example',
        [
          (unnamed(), [page]),
        ],
        placer: Placer(gazetteer: gazetteer),
        ledger: Ledger(),
      );
      tree.write(_known('W4TST'));
      final placer = Placer(gazetteer: gazetteer);
      tree.readAll().where((f) => f.callsign != null).forEach(placer.know);

      final later = Evidence(
        url: page.url,
        retrievedAt: DateTime.utc(2026, 12, 16),
      );
      writeRows(
        tree,
        'list.example',
        [
          (unnamed(), [later]),
        ],
        placer: placer,
        ledger: Ledger(),
      );

      final mine = tree.readAll().singleWhere(
        (f) => f.source == 'list.example',
      );
      expect(mine.relativePath, 'w4tst/146.940/list.example.yaml');
      expect(mine.firstSeen, DateTime.utc(2026, 10, 16));
      expect(mine.lastRead, DateTime.utc(2026, 12, 16));
      expect(Directory('${dir.path}/_unidentified').existsSync(), isFalse);
    });

    test('leaves out a row that is its own source\'s named one', () {
      final ledger = Ledger();
      final placer = Placer(gazetteer: gazetteer)..know(_known('W4TST'));
      final named = RepeaterRow(callsign: 'W4TST', outputHz: 146940000)
        ..location = const Location(city: 'Exampleburg');

      writeRows(
        tree,
        'list.example',
        [
          (named, [page]),
          (unnamed(), [page]),
        ],
        placer: placer,
        ledger: ledger,
      );

      expect(
        tree.readAll().where((f) => f.source == 'list.example'),
        hasLength(1),
      );
      expect(
        ledger.entries.map((e) => e.kind),
        contains('unidentified-beside-own'),
      );
    });

    group('the state from the page\'s address', () {
      SourceFacts written(RepeaterRow row, List<Evidence> pages) {
        writeRows(
          tree,
          'list.example',
          [(row, pages)],
          placer: Placer(gazetteer: gazetteer),
          ledger: Ledger(),
        );
        return tree.readAll().single;
      }

      RepeaterRow named({Location? at}) =>
          RepeaterRow(callsign: 'W4TST', outputHz: 146940000)
            ..location = at ?? const Location(city: 'Exampleburg');

      test('is written into a row that says none', () {
        final facts = written(named(), [page]);
        expect(facts.location?.region, 'VA');
        expect(facts.location?.country, 'US');
        expect(facts.location?.city, 'Exampleburg');
      });

      test('is written into one with no callsign, placed by it', () {
        final facts = written(unnamed(), [page]);
        expect(facts.grid, 'FM18');
        expect(facts.location?.region, 'VA');
      });

      test('but not over the state the row gives', () {
        final facts = written(
          named(
            at: const Location(city: 'Exampleburg', region: 'MD'),
          ),
          [page],
        );
        expect(facts.location?.region, 'MD');
      });

      test('nor when its pages name two states', () {
        expect(
          written(named(), [
            page,
            _at('https://list.example/search?state=Maryland'),
          ]).location?.region,
          isNull,
        );
      });

      test('nor when the address names none', () {
        expect(
          written(named(), [_at('https://list.example/all')]).location?.region,
          isNull,
        );
      });

      test('nor when the row is in another country', () {
        final facts = written(
          named(
            at: const Location(city: 'Hermosillo', country: 'MX'),
          ),
          [page],
        );
        expect(facts.location?.region, isNull);
        expect(facts.location?.country, 'MX');
      });

      test('from any query value that is one state', () {
        expect(
          usStateFromAddresses([Uri.parse('https://a.example/?st=Ohio&p=2')]),
          'OH',
        );
        expect(
          usStateFromAddresses([
            Uri.parse('https://a.example/?state=Ohio'),
            Uri.parse('https://a.example/?state=OH'),
          ]),
          'OH',
        );
        expect(
          usStateFromAddresses([Uri.parse('https://a.example/?state=Sonora')]),
          isNull,
        );
      });
    });

    test('notes a row it cannot place, and writes nothing for it', () {
      final ledger = Ledger();
      final tally = writeRows(
        tree,
        'list.example',
        [
          (RepeaterRow(outputHz: 146940000), [page]),
        ],
        placer: Placer(gazetteer: gazetteer),
        ledger: ledger,
      );
      expect(tally.unplaced, 1);
      expect(tree.readAll(), isEmpty);
      expect(ledger.entries.single.kind, 'unidentified-unplaced');
    });

    test('moves a repeater under its square to the callsign another source '
        'gives later', () {
      writeRows(
        tree,
        'list.example',
        [
          (unnamed(), [page]),
        ],
        placer: Placer(gazetteer: gazetteer),
        ledger: Ledger(),
      );
      // Then a council's list is read, which names it.
      tree.write(_known('W4TST'));

      final report = Placer(gazetteer: gazetteer).revisit(tree);

      expect(report.looked, 1);
      expect(report.matched, 1);
      final all = tree.readAll();
      expect(all, hasLength(2));
      expect(all.where((f) => f.callsign == null), isEmpty);
      final moved = all.singleWhere((f) => f.source == 'list.example');
      expect(moved.callsign, 'W4TST');
      expect(moved.callsignFrom, ['council.example']);
      expect(moved.firstSeen, DateTime.utc(2026, 10, 16));
      expect(Directory('${dir.path}/_unidentified').existsSync(), isFalse);

      // And again changes nothing.
      final again = Placer(gazetteer: gazetteer).revisit(tree);
      expect(again.looked, 0);
    });
  });
}
