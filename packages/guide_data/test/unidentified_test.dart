import 'dart:io';

import 'package:guide_data/facts_tree.dart';
import 'package:guide_data/guide_data.dart';
import 'package:test/test.dart';

void main() {
  final page = Evidence(
    url: Uri.parse('https://list.example/repeaters'),
    retrievedAt: DateTime.utc(2026, 10, 16),
  );

  group('Maidenhead locators', () {
    test('are right for known places', () {
      // ARRL HQ, Newington CT: FN31pr.
      expect(maidenhead(41.7148, -72.7272, pairs: 3), 'FN31pr');
      // Munich: JN58td.
      expect(maidenhead(48.1461, 11.6081, pairs: 3), 'JN58td');
      // Fredericksburg VA, a square.
      expect(maidenhead(38.2988, -77.4874), 'FM18');
      // Sydney: QF56.
      expect(maidenhead(-33.8688, 151.2093), 'QF56');
    });

    test('keep the far edges in the last field', () {
      expect(maidenhead(90, 180), 'RR99');
      expect(maidenhead(-90, -180), 'AA00');
    });

    test('refuse a place that is not one', () {
      expect(() => maidenhead(91, 0), throwsArgumentError);
      expect(() => maidenhead(0, double.nan), throwsArgumentError);
    });

    test('a square is four characters', () {
      expect(isGridSquare('FM18'), isTrue);
      expect(isGridSquare('fm18'), isFalse);
      expect(isGridSquare('FM18lh'), isFalse);
      expect(isGridSquare('SM18'), isFalse, reason: 'fields stop at R');
    });
  });

  group('a repeater with no callsign', () {
    SourceFacts unidentified() => SourceFacts(
      source: 'list.example',
      grid: 'fm18',
      outputHz: 146940000,
      pages: [page],
      accessTone: const Ctcss(79.7),
      location: const Location(city: 'Fredericksburg', region: 'VA'),
    );

    test('is filed under its square', () {
      final facts = unidentified();
      expect(facts.callsign, isNull);
      expect(facts.grid, 'FM18');
      expect(
        facts.relativePath,
        '_unidentified/fm18/146.940/list.example.yaml',
      );
      final back = SourceFacts.fromYaml(facts.toYaml());
      expect(back.callsign, isNull);
      expect(back.grid, 'FM18');
      expect(back.toYaml(), facts.toYaml());
      expect(facts.toYaml(), isNot(contains('callsign')));
    });

    test('needs a square, and only a square', () {
      expect(
        () => SourceFacts(
          source: 'list.example',
          outputHz: 146940000,
          pages: [page],
        ),
        throwsFormatException,
      );
      expect(
        () => SourceFacts(
          source: 'list.example',
          grid: 'FM18lh',
          outputHz: 146940000,
          pages: [page],
        ),
        throwsFormatException,
        reason: 'a subsquare claims more than a city says',
      );
    });

    test('filed under a callsign we inferred, says whose it was', () {
      final facts = unidentified().filed(
        callsign: 'W4TST',
        callsignFrom: ['council.example'],
      );
      expect(facts.relativePath, 'w4tst/146.940/list.example.yaml');
      expect(facts.callsignInferred, isTrue);
      expect(facts.toYaml(), contains('callsignFrom: ["council.example"]'));
      final back = SourceFacts.fromYaml(facts.toYaml());
      expect(back.callsignFrom, ['council.example']);
      // What the source said is as it was.
      expect((back.accessTone as Ctcss).hz, 79.7);
      expect(back.location!.city, 'Fredericksburg');
    });

    test('an inferred callsign needs both the callsign and whose', () {
      expect(
        () => unidentified().filed(grid: 'FM18', callsignFrom: ['x.example']),
        throwsFormatException,
      );
      expect(
        () => unidentified().filed(callsign: 'W4TST', callsignFrom: []),
        throwsFormatException,
      );
    });
  });

  group('the tree', () {
    late Directory dir;
    late FactsTree tree;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('unidentified');
      tree = FactsTree(dir);
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('reads repeaters with no callsign beside the others', () {
      tree.write(
        SourceFacts(
          source: 'list.example',
          grid: 'FM18',
          outputHz: 146940000,
          pages: [page],
        ),
      );
      tree.write(
        SourceFacts(
          source: 'list.example',
          callsign: 'W4TST',
          outputHz: 147000000,
          pages: [page],
        ),
      );
      final all = tree.readAll();
      expect(all, hasLength(2));
      expect(all.where((f) => f.callsign == null).single.grid, 'FM18');
      expect(tree.sources(), {'list.example'});
    });

    test('deletes a file, and the directories it leaves empty', () {
      final facts = SourceFacts(
        source: 'list.example',
        grid: 'FM18',
        outputHz: 146940000,
        pages: [page],
      );
      tree.write(facts);
      expect(tree.exists(facts.relativePath), isTrue);
      expect(tree.delete(facts.relativePath), isTrue);
      expect(tree.exists(facts.relativePath), isFalse);
      expect(tree.delete(facts.relativePath), isFalse);
      expect(Directory('${dir.path}/_unidentified').existsSync(), isFalse);
      expect(dir.existsSync(), isTrue);
    });

    test('takes a source out of the unidentified too', () {
      tree.write(
        SourceFacts(
          source: 'list.example',
          grid: 'FM18',
          outputHz: 146940000,
          pages: [page],
        ),
      );
      expect(tree.removeSource('list.example'), 1);
      expect(tree.readAll(), isEmpty);
    });
  });
}
