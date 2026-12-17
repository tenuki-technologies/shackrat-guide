import 'dart:io';

import 'package:guide_data/facts_tree.dart';
import 'package:guide_data/guide_data.dart';
import 'package:test/test.dart';

SourceFacts _facts(String source, String call, List<DateTime> read) =>
    SourceFacts(
      source: source,
      callsign: call,
      outputHz: 146940000,
      pages: [
        for (var i = 0; i < read.length; i++)
          Evidence(url: Uri.parse('https://$source/p$i'), retrievedAt: read[i]),
      ],
    );

void main() {
  late Directory dir;
  late FactsTree tree;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('latest_by_source');
    tree = FactsTree(dir);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('is the latest page read, for each source', () {
    tree.write(_facts('a.example', 'W0AAA', [DateTime.utc(2026, 10, 1)]));
    tree.write(
      _facts('a.example', 'W0AAB', [
        DateTime.utc(2026, 10, 3),
        DateTime.utc(2026, 10, 2),
      ]),
    );
    tree.write(_facts('b.example', 'W0BBB', [DateTime.utc(2026, 9, 1)]));
    expect(tree.latestBySource(), {
      'a.example': DateTime.utc(2026, 10, 3),
      'b.example': DateTime.utc(2026, 9, 1),
    });
  });

  test('is empty for an empty tree, or none', () {
    expect(tree.latestBySource(), isEmpty);
    expect(
      FactsTree(Directory('${dir.path}/nowhere')).latestBySource(),
      isEmpty,
    );
  });

  test('passes over a file it cannot read, which readAll would report', () {
    tree.write(_facts('a.example', 'W0AAA', [DateTime.utc(2026, 10, 1)]));
    File('${dir.path}/w0bbb/146.940/b.example.yaml')
      ..createSync(recursive: true)
      ..writeAsStringSync('not: [a fact');
    expect(tree.latestBySource(), {'a.example': DateTime.utc(2026, 10, 1)});
    expect(() => tree.readAll(), throwsFormatException);
  });
}
