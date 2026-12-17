/// The facts tree on disk: one file per source per repeater, so that
/// everything from a source can be taken out at once.
///
/// Separate from `guide_data.dart` because it uses `dart:io`, which a
/// website or an app can't; they read the published files, and this is for
/// the crawler and the tools that build them.
library;

import 'dart:io';

import 'src/source_facts.dart';

export 'src/source_facts.dart' show SourceFacts, normalizeSourceName;

/// A directory laid out as `<callsign>/<MHz>/<source>.yaml`, each file a
/// [SourceFacts] (docs/GUIDE.md, "The facts tree"), and for repeaters a
/// source gives no callsign for, `_unidentified/<square>/<MHz>/<source>.yaml`.
class FactsTree {
  FactsTree(this.root);

  final Directory root;

  /// Writes [facts] to its place, replacing what that source said before
  /// about that repeater: a source's file is its latest view. Except when
  /// it was first seen: the file it replaces may say earlier, and that's
  /// kept. A file there that can't be read is replaced, keeping nothing.
  void write(SourceFacts facts) {
    final file = File('${_rootPath()}/${facts.relativePath}');
    var written = facts;
    if (file.existsSync()) {
      try {
        final before = SourceFacts.fromYaml(file.readAsStringSync());
        written = facts.seenSince(before.firstSeen!);
      } on FormatException {
        // Nothing to keep.
      }
    }
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(written.toYaml());
  }

  /// Every file in the tree. [FormatException], naming the file, if one
  /// can't be read -- or if it isn't where its contents say it belongs
  /// (moved by hand, or edited), since the path is what finds it again.
  List<SourceFacts> readAll() {
    final all = <SourceFacts>[];
    for (final file in _files()) {
      final SourceFacts facts;
      try {
        facts = SourceFacts.fromYaml(file.file.readAsStringSync());
      } on FormatException catch (e) {
        throw FormatException('${file.relative}: ${e.message}');
      }
      if (facts.relativePath != file.relative) {
        throw FormatException(
          '${file.relative} says it is ${facts.relativePath}: '
          'put it where it belongs, or fix it',
        );
      }
      all.add(facts);
    }
    return all;
  }

  /// The sources with any file in the tree.
  Set<String> sources() => {
    for (final file in _files()) _sourceOf(file.relative),
  };

  /// For each source, when any of its pages was last read: how a scan that
  /// was interrupted knows which sites it has done. A file that can't be
  /// read is skipped, not an error: this is only to decide what to do next,
  /// and a damaged file is [readAll]'s to report.
  Map<String, DateTime> latestBySource() {
    final latest = <String, DateTime>{};
    for (final file in _files()) {
      final SourceFacts facts;
      try {
        facts = SourceFacts.fromYaml(file.file.readAsStringSync());
      } on FormatException {
        continue;
      }
      for (final page in facts.pages) {
        final known = latest[facts.source];
        if (known == null || page.retrievedAt.isAfter(known)) {
          latest[facts.source] = page.retrievedAt;
        }
      }
    }
    return latest;
  }

  /// Deletes the file at [relativePath] (as [SourceFacts.relativePath] has
  /// it), and the directories it leaves empty; whether there was one. For a
  /// repeater filed again under another name: one with no callsign that
  /// has been matched to one.
  bool delete(String relativePath) {
    final file = File('${_rootPath()}/$relativePath');
    if (!file.existsSync()) return false;
    file.deleteSync();
    _pruneEmpty(file.parent);
    return true;
  }

  /// When the file at [relativePath] says its repeater was first seen, or
  /// null if there's none or it can't be read: for a repeater filed again
  /// under another name, which keeps it.
  DateTime? firstSeen(String relativePath) {
    final file = File('${_rootPath()}/$relativePath');
    if (!file.existsSync()) return null;
    try {
      return SourceFacts.fromYaml(file.readAsStringSync()).firstSeen;
    } on FormatException {
      return null;
    }
  }

  /// Whether there's a file at [relativePath].
  bool exists(String relativePath) =>
      File('${_rootPath()}/$relativePath').existsSync();

  /// Takes out everything that came from [source], and from any host
  /// under it (`www.example.org` goes with `example.org`): for when a
  /// source asks, or has a claim against it, and its data has to go.
  /// Returns how many files it deleted. Directories left empty go too.
  ///
  /// It finds files by name, so it touches nothing a source didn't write,
  /// and what's published has to be built again from what's left. **A
  /// repository keeps its history**: for data already pushed, taking a
  /// source out of the next version isn't taking it out of the past.
  int removeSource(String source) {
    final name = normalizeSourceName(source);
    var removed = 0;
    for (final file in _files()) {
      final owner = _sourceOf(file.relative);
      if (owner != name && !owner.endsWith('.$name')) continue;
      file.file.deleteSync();
      removed++;
      _pruneEmpty(file.file.parent);
    }
    return removed;
  }

  String _rootPath() {
    var path = root.path.replaceAll('\\', '/');
    while (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return path;
  }

  /// The `.yaml` files three levels down, and four under `_unidentified/`,
  /// which are the only ones the tree is made of. Links aren't followed.
  List<({File file, String relative})> _files() {
    if (!root.existsSync()) return const [];
    final prefix = '${_rootPath()}/';
    final found = <({File file, String relative})>[];
    for (final entity in root.listSync(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final path = entity.path.replaceAll('\\', '/');
      if (!path.startsWith(prefix) || !path.endsWith('.yaml')) continue;
      final relative = path.substring(prefix.length);
      final depth = relative.split('/').length;
      final unidentified = relative.startsWith(
        '${SourceFacts.unidentifiedDirectory}/',
      );
      if (depth != (unidentified ? 4 : 3)) continue;
      found.add((file: entity, relative: relative));
    }
    return found;
  }

  static String _sourceOf(String relative) {
    final file = relative.split('/').last;
    return file.substring(0, file.length - '.yaml'.length);
  }

  /// Removes [directory], and its parents, while they're empty -- but never
  /// the root.
  void _pruneEmpty(Directory directory) {
    final stop = _rootPath();
    var current = directory;
    while (current.path.replaceAll('\\', '/') != stop &&
        current.existsSync() &&
        current.listSync().isEmpty) {
      current.deleteSync();
      current = current.parent;
    }
  }
}
