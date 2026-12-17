// The Guide's code is to be GPL and ShackRat is proprietary, so the two
// mustn't depend on each other (README.md, "The licence line"). Since the
// Guide left ShackRat's repository (16 Dec 2026), ShackRat can't import it
// without taking it on as a dependency, which its own repository checks.
// What's left to check here is the other half: that nothing in this
// repository depends on ShackRat's packages.
//
// Runs from packages/guide_data, as `dart test` does.
import 'dart:io';

import 'package:test/test.dart';

/// ShackRat's own packages, by the names they're imported or depended on by.
const _shackrat = ['shackrat', 'shackrat_core', 'serial_io', 'sound_io', 'ftx'];

/// An import of, or a pubspec dependency on, one of [names].
RegExp _uses(List<String> names) {
  final any = names.join('|');
  return RegExp("package:($any)/|^\\s*($any)\\s*:", multiLine: true);
}

/// The Dart files and pubspecs under [dir], not looking inside what's
/// generated or fetched.
Iterable<File> _sources(Directory dir) sync* {
  if (!dir.existsSync()) return;
  for (final entity in dir.listSync(recursive: true, followLinks: false)) {
    final path = entity.path.replaceAll('\\', '/');
    if (entity is! File ||
        path.contains('/.dart_tool/') ||
        path.contains('/build/') ||
        path.endsWith('/boundary_test.dart')) {
      continue;
    }
    if (path.endsWith('.dart') || path.endsWith('/pubspec.yaml')) yield entity;
  }
}

List<String> _offenders(Iterable<File> files, RegExp pattern) => [
  for (final file in files)
    if (pattern.hasMatch(file.readAsStringSync())) file.path,
];

void main() {
  test('the Guide depends on nothing of ShackRat\'s', () {
    final files = _sources(Directory('../..')).toList();
    expect(files, isNotEmpty, reason: 'run from packages/guide_data');
    expect(_offenders(files, _uses(_shackrat)), isEmpty);
  });

  test('the check finds a use when there is one', () {
    expect(
      _uses(_shackrat).hasMatch("import 'package:shackrat_core/x.dart';"),
      isTrue,
    );
    expect(_uses(_shackrat).hasMatch('  serial_io:\n'), isTrue);
    expect(
      _uses(_shackrat).hasMatch("import 'package:guide_data/x.dart';"),
      isFalse,
    );
  });
}
