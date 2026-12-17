import 'dart:io';

import 'clubs.dart';

/// The clubs, as a directory of facts: **a file for each website each club
/// has been found at**, `<root>/<CALLSIGN>/<host>.yaml`, written alone and
/// whole.
///
/// There's no one right website for a club. Finders find them different
/// ways (an owner's say, a coordinator's link, a link on another club's page,
/// a guess at an address that the page then bore out) and a club can have
/// more than one; each is kept, with how it was found, and the picture of a
/// club is all of them. A finder only ever writes its own files, so two
/// can run at once, an edit by hand is a file, and a change in git is one.
///
/// A site already there is left as it was found: later findings of the same
/// site don't replace the first.
class ClubTree {
  ClubTree(this.root);

  final Directory root;

  /// A club that has been found, at a website, as the key finders ask by:
  /// `W0TST example.org`, the site without `www.`.
  static String key(String callsign, Uri website) =>
      '${callsign.toUpperCase()} ${siteName(website)}';

  /// [website]'s host as a file name: lower case, no `www.`, only letters,
  /// digits, dots and hyphens.
  static String siteName(Uri website) {
    var host = website.host.toLowerCase();
    if (host.startsWith('www.')) host = host.substring(4);
    host = host.replaceAll(RegExp(r'[^a-z0-9.-]+'), '-');
    host = host.replaceAll(RegExp(r'^[.-]+|[.-]+$'), '');
    return host.isEmpty ? 'unknown' : host;
  }

  File _fileFor(Club club) =>
      File('${root.path}/${club.callsign}/${siteName(club.website)}.yaml');

  /// Whether [club]'s site is already kept for it.
  bool has(Club club) => _fileFor(club).existsSync();

  /// Keeps [club], unless that site is already kept for that callsign;
  /// whether it did. Written to a file of its own and moved into place, so
  /// a reader never sees half of it.
  bool add(Club club) {
    final file = _fileFor(club);
    if (file.existsSync()) return false;
    file.parent.createSync(recursive: true);
    final partial = File('${file.path}.part');
    partial.writeAsStringSync(encodeClub(club));
    partial.renameSync(file.path);
    return true;
  }

  /// Every club kept, once for each website. [FormatException], naming the
  /// file, if one can't be read or isn't where it says it belongs.
  List<Club> readAll() {
    final all = <Club>[];
    if (!root.existsSync()) return all;
    for (final dir in root.listSync(followLinks: false)) {
      if (dir is! Directory) continue;
      for (final entity in dir.listSync(followLinks: false)) {
        if (entity is! File || !entity.path.endsWith('.yaml')) continue;
        final Club club;
        try {
          club = parseClub(entity.readAsStringSync());
        } on FormatException catch (e) {
          throw FormatException('${entity.path}: ${e.message}');
        }
        final dirName = dir.uri.pathSegments.where((s) => s.isNotEmpty).last;
        if (club.callsign != dirName ||
            !_fileFor(club).path.endsWith(entity.uri.pathSegments.last)) {
          throw FormatException(
            '${entity.path} says it is ${club.callsign}, '
            '${siteName(club.website)}: put it where it belongs, or fix it',
          );
        }
        all.add(club);
      }
    }
    all.sort((a, b) {
      final byCall = a.callsign.compareTo(b.callsign);
      return byCall != 0
          ? byCall
          : siteName(a.website).compareTo(siteName(b.website));
    });
    return all;
  }

  /// The callsigns with a website kept.
  Set<String> get callsigns => {for (final c in readAll()) c.callsign};

  /// The `CALLSIGN site` keys ([key]) of every club kept, which is what a
  /// finder asks to know whether it has already found a site.
  Set<String> get keys => {
    for (final c in readAll()) key(c.callsign, c.website),
  };
}

/// A list of callsigns kept in a text file, one a line: which clubs a
/// finder has already tried, so a run stopped halfway goes on from there.
class CallsignLog {
  CallsignLog(this.file)
    : _seen = {
        if (file.existsSync())
          ...file
              .readAsLinesSync()
              .map((l) => l.trim())
              .where((l) => l.isNotEmpty),
      };

  final File file;
  final Set<String> _seen;

  Set<String> get seen => _seen;

  void add(String callsign) {
    if (_seen.add(callsign)) {
      file.writeAsStringSync('$callsign\n', mode: FileMode.append);
    }
  }
}
