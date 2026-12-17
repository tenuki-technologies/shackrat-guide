import 'package:guide_crawler/guide_crawler.dart';
import 'package:test/test.dart';

void main() {
  final a = Uri.parse('https://a.example/one#frag');
  final b = Uri.parse('https://www.b.example/two');

  test('counts sightings of the same kind and label, over pages and sites', () {
    final ledger = Ledger();
    ledger.note('table-column', 'Color Code', page: a, example: '1');
    ledger.note('table-column', 'Color Code', page: a, example: '2');
    ledger.note('table-column', 'Color Code', page: b, example: '3');
    ledger.note('table-column', 'Other', page: b);
    final entry = ledger.entries.first;
    expect(entry.label, 'Color Code');
    expect(entry.count, 3);
    expect(entry.pages, {'https://a.example/one', 'https://www.b.example/two'});
    expect(entry.sites, {'a.example', 'b.example'});
  });

  test('keeps only a few distinct examples, cut short', () {
    final ledger = Ledger();
    for (final v in ['1', '1', '2', '3', '4', '5', 'x' * 100]) {
      ledger.note('k', 'l', page: a, example: v);
    }
    expect(ledger.entries.single.examples, ['1', '2', '3']);
    final long = Ledger()..note('k', 'l', page: a, example: 'y' * 100);
    expect(long.entries.single.examples.single, hasLength(60));
  });

  test('keeps no example when it is not given, and none that is empty', () {
    final ledger = Ledger()
      ..note('personal-column', 'Trustee', page: a)
      ..note('k', 'l', page: a, example: '   ');
    expect(ledger.entries.every((e) => e.examples.isEmpty), isTrue);
  });

  test('puts the most frequent first, then by kind and label', () {
    final ledger = Ledger()
      ..note('b', 'x', page: a)
      ..note('a', 'x', page: a)
      ..note('c', 'x', page: a)
      ..note('c', 'x', page: b);
    expect([for (final e in ledger.entries) e.kind], ['c', 'a', 'b']);
  });

  test('writes YAML that reads back, with the examples it has', () {
    final ledger = Ledger()
      ..note('table-column', 'Color "Code"', page: a, example: '1')
      ..note('data-file', 'csv', page: b);
    final yaml = ledger.toYaml(generated: DateTime.utc(2026, 10, 11));
    expect(yaml, contains('generated: "2026-10-11T00:00:00.000Z"'));
    expect(yaml, contains('label: "Color \\"Code\\""'));
    expect(yaml, contains('examples: ["1"]'));
    expect(yaml, contains('sites: ["b.example"]'));
    // The second has no examples line.
    expect(RegExp('examples').allMatches(yaml), hasLength(1));
  });

  test('is an empty list when nothing was met', () {
    expect(Ledger().toYaml(), contains('items: []'));
    expect(Ledger().isEmpty, isTrue);
  });

  test('takes in what another ledger noted', () {
    final page = Uri.parse('https://a.example/list');
    final other = Uri.parse('https://b.example/list');
    final ledger = Ledger()
      ..note('table-column', 'Notes', page: page, example: 'x');
    final more = Ledger()
      ..note('table-column', 'Notes', page: other, example: 'y')
      ..note('data-file', 'pdf', page: other);

    ledger.addAll(more);

    final notes = ledger.entries.firstWhere((e) => e.kind == 'table-column');
    expect(notes.count, 2);
    expect(notes.sites, {'a.example', 'b.example'});
    expect(notes.examples, ['x', 'y']);
    expect(ledger.entries, hasLength(2));
  });
}
