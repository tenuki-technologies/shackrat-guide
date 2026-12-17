import 'dart:io';

import 'package:guide_data/facts_tree.dart';
import 'package:guide_data/guide_data.dart';
import 'package:test/test.dart';

/// Invented, for tests only: no real repeater, no real source.
SourceFacts _facts({
  String source = 'club.example.org',
  String callsign = 'W0TEST',
  int outputHz = 146940000,
  int? inputHz = 146340000,
  DateTime? read,
  DateTime? firstSeen,
}) => SourceFacts(
  source: source,
  callsign: callsign,
  firstSeen: firstSeen,
  outputHz: outputHz,
  inputHz: inputHz,
  modes: {RepeaterMode.fm},
  accessTone: const Ctcss(100.0),
  location: const Location(city: 'Exampletown', region: 'IN'),
  owner: 'Example Radio Club',
  pages: [
    Evidence(
      url: Uri.parse('https://$source/repeaters'),
      retrievedAt: read ?? DateTime.utc(2026, 10, 11, 12),
    ),
  ],
);

void main() {
  group('a source\'s facts', () {
    test('belong at callsign / megahertz / source', () {
      expect(_facts().relativePath, 'w0test/146.940/club.example.org.yaml');
      expect(
        _facts(callsign: 'K4XYZ', outputHz: 147015000).relativePath,
        'k4xyz/147.015/club.example.org.yaml',
      );
    });

    test('say when the input is the standard offset assumed', () {
      final said = SourceFacts.fromYaml(_facts().toYaml());
      expect(said.inputAssumed, isFalse);
      expect(said.toYaml(), isNot(contains('inputAssumed')));

      final assumed = SourceFacts(
        source: 'club.example.org',
        callsign: 'W0TEST',
        outputHz: 146940000,
        inputHz: 146340000,
        inputAssumed: true,
        pages: _facts().pages,
      );
      final back = SourceFacts.fromYaml(assumed.toYaml());
      expect(back.inputAssumed, isTrue);
      expect(back.inputHz, 146340000);
    });

    test('write a frequency as whole numbers, to the digit it needs', () {
      String mhz(int hz) => _facts(outputHz: hz).relativePath.split('/')[1];
      expect(mhz(147015000), '147.015');
      expect(mhz(146940000), '146.940');
      expect(mhz(927137500), '927.1375');
      expect(mhz(1294500000), '1294.500');
      expect(mhz(53010000), '53.010');
      expect(mhz(146999999), '146.999999');
    });

    test('name a source by its host, without www and in lower case', () {
      expect(_facts(source: 'WWW.Club.Example.org').source, 'club.example.org');
      expect(_facts(source: 'club.example.org').source, 'club.example.org');
    });

    test('refuse a source name that could be a path', () {
      for (final bad in [
        '../x',
        'a/b',
        r'a\b',
        '..',
        '',
        'a b',
        'a..b',
        '.a.example',
        'a.example.',
      ]) {
        expect(() => _facts(source: bad), throwsFormatException, reason: bad);
      }
    });

    test('keep a portable callsign out of the path\'s way', () {
      expect(
        _facts(callsign: 'W0TEST/R').relativePath,
        'w0test-r/146.940/club.example.org.yaml',
      );
      expect(() => _facts(callsign: '../ABC'), throwsFormatException);
    });

    test('need a page they were read from', () {
      expect(
        () => SourceFacts(
          source: 'a.example',
          callsign: 'W0TEST',
          outputHz: 146940000,
          pages: const [],
        ),
        throwsFormatException,
      );
    });

    test(
      'say only what the source said, and keep "none" apart from "not said"',
      () {
        final bare = SourceFacts(
          source: 'a.example',
          callsign: 'W0TEST',
          outputHz: 146940000,
          pages: [
            Evidence(
              url: Uri.parse('https://a.example/'),
              retrievedAt: DateTime.utc(2026),
            ),
          ],
          accessTone: const NoTone(),
        );
        final back = SourceFacts.fromYaml(bare.toYaml());
        expect(back.inputHz, isNull);
        expect(back.modes, isNull);
        expect(back.location, isNull);
        expect(back.accessTone, isA<NoTone>());
      },
    );

    test('are read back as they were written, and never carry a quotation', () {
      final text = _facts().toYaml();
      final back = SourceFacts.fromYaml(text);
      expect(back.toYaml(), text);
      expect(back.callsign, 'W0TEST');
      expect(back.inputHz, 146340000);
      expect((back.accessTone as Ctcss).hz, 100.0);
      expect(back.pages.single.excerpt, isNull);
      expect(text, isNot(contains('excerpt')));
    });

    test('name what is wrong in a file', () {
      expect(() => SourceFacts.fromYaml('- a list'), throwsFormatException);
      expect(
        () => SourceFacts.fromYaml(
          'source: "a.example"\ncallsign: "W0TEST"\noutputHz: "146.94"\n'
          'pages:\n  - {"url":"https://a.example/","retrievedAt":"2026-01-01T00:00:00Z"}\n',
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('outputHz'),
          ),
        ),
      );
    });
  });

  group('when a repeater was first seen', () {
    test('is its earliest page when nothing says otherwise', () {
      final facts = SourceFacts(
        source: 'club.example.org',
        callsign: 'W0TEST',
        outputHz: 146940000,
        pages: [
          Evidence(
            url: Uri.parse('https://club.example.org/b'),
            retrievedAt: DateTime.utc(2026, 10, 12),
          ),
          Evidence(
            url: Uri.parse('https://club.example.org/a'),
            retrievedAt: DateTime.utc(2026, 10, 11),
          ),
        ],
      );
      expect(facts.firstSeen, DateTime.utc(2026, 10, 11));
      expect(facts.lastRead, DateTime.utc(2026, 10, 12));
    });

    test('is written, and read back', () {
      final facts = _facts(firstSeen: DateTime.utc(2026, 9, 1));
      expect(facts.toYaml(), contains('firstSeen: "2026-09-01T00:00:00.000Z"'));
      expect(
        SourceFacts.fromYaml(facts.toYaml()).firstSeen,
        DateTime.utc(2026, 9, 1),
      );
    });

    test('is the earliest page in a file written before it was kept', () {
      final old = _facts().toYaml().split('\n')
        ..removeWhere((l) => l.startsWith('firstSeen'));
      expect(
        SourceFacts.fromYaml(old.join('\n')).firstSeen,
        DateTime.utc(2026, 10, 11, 12),
      );
    });

    test('is refused if it is not a date, or after the last reading', () {
      final yaml = _facts().toYaml();
      expect(
        () => SourceFacts.fromYaml(
          yaml.replaceFirst(RegExp('firstSeen: .*'), 'firstSeen: "soon"'),
        ),
        throwsFormatException,
      );
      expect(
        () => _facts(firstSeen: DateTime.utc(2026, 12, 1)),
        throwsFormatException,
      );
    });

    test('goes with the facts when they are filed again', () {
      final facts = _facts(firstSeen: DateTime.utc(2026, 9, 1));
      expect(
        facts.filed(callsign: 'K4XYZ', callsignFrom: ['a.example']).firstSeen,
        DateTime.utc(2026, 9, 1),
      );
    });
  });

  group('the tree', () {
    late Directory dir;
    late FactsTree tree;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('facts_tree_test');
      tree = FactsTree(dir);
    });
    tearDown(() => dir.deleteSync(recursive: true));

    List<String> files() => [
      for (final f in dir.listSync(recursive: true))
        if (f is File)
          f.path.substring(dir.path.length + 1).replaceAll('\\', '/'),
    ]..sort();

    test('keeps a file per source per repeater', () {
      tree.write(_facts());
      tree.write(_facts(source: 'other.example.net'));
      tree.write(_facts(callsign: 'K4XYZ', outputHz: 147015000));
      expect(files(), [
        'k4xyz/147.015/club.example.org.yaml',
        'w0test/146.940/club.example.org.yaml',
        'w0test/146.940/other.example.net.yaml',
      ]);
      expect(tree.readAll(), hasLength(3));
      expect(tree.sources(), {'club.example.org', 'other.example.net'});
    });

    test('keeps a source\'s latest view of a repeater, not both', () {
      tree.write(_facts(inputHz: 146340000));
      tree.write(_facts(inputHz: 146640000));
      final all = tree.readAll();
      expect(all, hasLength(1));
      expect(all.single.inputHz, 146640000);
    });

    test('keeps when a repeater was first seen, reading it again', () {
      tree.write(_facts(read: DateTime.utc(2026, 10, 11)));
      tree.write(_facts(read: DateTime.utc(2026, 12, 16), inputHz: 146640000));
      final again = tree.readAll().single;
      expect(again.firstSeen, DateTime.utc(2026, 10, 11));
      expect(again.lastRead, DateTime.utc(2026, 12, 16));
      expect(again.inputHz, 146640000);
      expect(
        tree.firstSeen('w0test/146.940/club.example.org.yaml'),
        DateTime.utc(2026, 10, 11),
      );
      expect(tree.firstSeen('w0test/146.940/nobody.example.yaml'), isNull);
    });

    test('keeps the earlier of the two first-seen dates', () {
      tree.write(_facts(read: DateTime.utc(2026, 12, 1)));
      tree.write(
        _facts(
          read: DateTime.utc(2026, 12, 16),
          firstSeen: DateTime.utc(2026, 9, 1),
        ),
      );
      expect(tree.readAll().single.firstSeen, DateTime.utc(2026, 9, 1));
    });

    test('replaces a file it cannot read, keeping nothing of it', () {
      final path = 'w0test/146.940/club.example.org.yaml';
      File('${dir.path}/$path')
        ..createSync(recursive: true)
        ..writeAsStringSync('not: [facts');
      expect(tree.firstSeen(path), isNull);
      tree.write(_facts(read: DateTime.utc(2026, 12, 16)));
      expect(tree.readAll().single.firstSeen, DateTime.utc(2026, 12, 16));
    });

    test('is empty when there is nothing, or no directory', () {
      expect(tree.readAll(), isEmpty);
      expect(FactsTree(Directory('${dir.path}/nowhere')).readAll(), isEmpty);
      expect(
        FactsTree(Directory('${dir.path}/nowhere')).removeSource('a.x'),
        0,
      );
    });

    group('taking out a source', () {
      setUp(() {
        tree.write(_facts(source: 'example.org'));
        tree.write(_facts(source: 'www.example.org', callsign: 'K4XYZ'));
        tree.write(_facts(source: 'sub.example.org', callsign: 'N9ABC'));
        tree.write(_facts(source: 'other.example.net'));
        tree.write(_facts(source: 'notexample.org'));
        tree.write(
          _facts(source: 'example.org', callsign: 'K4XYZ', outputHz: 444000000),
        );
      });

      test('deletes all of it, and its subdomains, and nothing else', () {
        // `www.` is the same source as the bare name, so one file here is
        // example.org's own under K4XYZ's first frequency.
        final removed = tree.removeSource('example.org');
        expect(removed, 4);
        expect(tree.sources(), {'other.example.net', 'notexample.org'});
        expect(files(), [
          'w0test/146.940/notexample.org.yaml',
          'w0test/146.940/other.example.net.yaml',
        ]);
      });

      test('leaves no empty directories behind, and keeps the root', () {
        tree.removeSource('example.org');
        tree.removeSource('other.example.net');
        tree.removeSource('notexample.org');
        expect(dir.existsSync(), isTrue);
        expect(dir.listSync(), isEmpty);
      });

      test('says how many it took, and nothing the second time', () {
        expect(tree.removeSource('other.example.net'), 1);
        expect(tree.removeSource('other.example.net'), 0);
      });

      test('will not be given a path', () {
        expect(() => tree.removeSource('../'), throwsFormatException);
        expect(() => tree.removeSource(''), throwsFormatException);
        expect(files(), hasLength(6));
      });

      test('does not touch what is not in the tree\'s shape', () {
        File('${dir.path}/README.yaml').writeAsStringSync('keep: me');
        Directory('${dir.path}/w0test/146.940/deeper').createSync();
        File(
          '${dir.path}/w0test/146.940/deeper/example.org.yaml',
        ).writeAsStringSync('keep: me');
        tree.removeSource('example.org');
        expect(File('${dir.path}/README.yaml').existsSync(), isTrue);
        expect(
          File(
            '${dir.path}/w0test/146.940/deeper/example.org.yaml',
          ).existsSync(),
          isTrue,
        );
      });
    });

    test('says which file is wrong, and which is out of place', () {
      tree.write(_facts());
      File(
        '${dir.path}/w0test/146.940/club.example.org.yaml',
      ).writeAsStringSync('source: "club.example.org"\n');
      expect(
        () => tree.readAll(),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('w0test/146.940/club.example.org.yaml'),
          ),
        ),
      );
      // A good file moved to the wrong place: the path is how it's found.
      File('${dir.path}/w0test/146.940/club.example.org.yaml').deleteSync();
      final moved = File('${dir.path}/w0test/147.000/club.example.org.yaml');
      moved.parent.createSync(recursive: true);
      moved.writeAsStringSync(_facts().toYaml());
      expect(
        () => tree.readAll(),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('put it where it belongs'),
          ),
        ),
      );
    });
  });
}
