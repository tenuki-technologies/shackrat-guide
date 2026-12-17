import 'dart:convert';

import 'package:yaml/yaml.dart';

/// How a club came to be on the list: the method, and when.
class Found {
  const Found({required this.via, required this.on, this.detail});

  /// What found it: `fcc-uls` (the FCC's licence database), `web-search`,
  /// or `owner` (put there by hand). Free text, so a new way of finding
  /// clubs needs no change here.
  final String via;

  /// The day it was found, UTC.
  final DateTime on;

  /// The query, file or page, if it helps someone find it again.
  final String? detail;
}

/// An amateur radio club, as a place for the crawler to start: where its
/// website is.
///
/// **City and region only, never a street address or a person's name.**
/// A club's licence record can carry its trustee's name and home address,
/// which are a private person's, and nothing here needs them.
class Club {
  Club({
    required this.name,
    required String callsign,
    required this.website,
    required this.found,
    this.city,
    this.region,
    this.country,
    this.notes,
  }) : callsign = callsign.trim().toUpperCase() {
    if (name.trim().isEmpty) {
      throw const FormatException('A club needs a name');
    }
    if (!_callsign.hasMatch(this.callsign)) {
      throw FormatException('"$callsign" is not a callsign (club "$name")');
    }
    if ((website.scheme != 'http' && website.scheme != 'https') ||
        website.host.isEmpty) {
      throw FormatException('"$website" is not a web address (club "$name")');
    }
    if (found.via.trim().isEmpty) {
      throw FormatException('Club "$name" says nothing of how it was found');
    }
  }

  final String name;

  /// Upper case: `W9ABC`.
  final String callsign;

  /// Where to start reading: the club's own site.
  final Uri website;

  final Found found;

  final String? city;

  /// A state, province or the like, as written.
  final String? region;

  /// An ISO 3166-1 alpha-2 code: `US`.
  final String? country;

  final String? notes;

  /// Letters and digits, with at least one of each, as callsigns are.
  static final _callsign = RegExp(r'^(?=.*[0-9])(?=.*[A-Z])[A-Z0-9]{3,8}$');
}

/// The clubs in [yaml] (a list in the old guide/sources/clubs.yaml, which `ClubTree` has replaced).
/// [FormatException] naming the club, if one is wrong.
List<Club> parseClubs(String yaml) {
  final Object? document = loadYaml(yaml);
  if (document is! YamlMap) {
    throw const FormatException('The clubs file must be a map');
  }
  final list = document['clubs'];
  if (list == null) return const [];
  if (list is! YamlList) throw const FormatException('"clubs" must be a list');
  return [
    for (final item in list)
      if (item is YamlMap)
        _club(item)
      else
        throw FormatException('Each of "clubs" must be a map: $item'),
  ];
}

Club _club(YamlMap item) {
  String? text(String key) {
    final value = item[key];
    if (value == null) return null;
    if (value is String) return value;
    throw FormatException('"$key" is not text (club ${item['name']})');
  }

  String need(String key) =>
      text(key) ??
      (throw FormatException('"$key" is missing (club ${item['name']})'));

  final found = item['found'];
  if (found is! YamlMap || found['via'] is! String) {
    throw FormatException('"found" needs a via (club ${item['name']})');
  }
  final when = DateTime.tryParse('${found['on']}');
  if (when == null) {
    throw FormatException('"found" needs an on date (club ${item['name']})');
  }
  final website = Uri.tryParse(need('website'));
  if (website == null) {
    throw FormatException('"website" is not an address (club ${item['name']})');
  }
  return Club(
    name: need('name'),
    callsign: need('callsign'),
    website: website,
    found: Found(
      via: found['via'] as String,
      on: DateTime.utc(when.year, when.month, when.day),
      detail: found['detail'] is String ? found['detail'] as String : null,
    ),
    city: text('city'),
    region: text('region'),
    country: text('country'),
    notes: text('notes'),
  );
}

/// [clubs] as the clubs file: sorted by callsign and then name, so that
/// running a finder again changes only what it found anew. Every string is
/// double-quoted JSON, which is also YAML, so nothing needs escaping by
/// hand and a name that looks like a number or a date stays text.
String encodeClubs(Iterable<Club> clubs) {
  final sorted = clubs.toList()
    ..sort((a, b) {
      final byCall = a.callsign.compareTo(b.callsign);
      return byCall != 0 ? byCall : a.name.compareTo(b.name);
    });
  if (sorted.isEmpty) return 'clubs: []\n';
  String q(String s) => jsonEncode(s);
  final out = StringBuffer('clubs:\n');
  for (final club in sorted) {
    out
      ..writeln('  - name: ${q(club.name)}')
      ..writeln('    callsign: ${q(club.callsign)}')
      ..writeln('    website: ${q(club.website.toString())}');
    if (club.city != null) out.writeln('    city: ${q(club.city!)}');
    if (club.region != null) out.writeln('    region: ${q(club.region!)}');
    if (club.country != null) out.writeln('    country: ${q(club.country!)}');
    if (club.notes != null) out.writeln('    notes: ${q(club.notes!)}');
    final day = club.found.on.toUtc().toIso8601String().substring(0, 10);
    out
      ..writeln('    found:')
      ..writeln('      via: ${q(club.found.via)}')
      ..writeln('      on: ${q(day)}');
    if (club.found.detail != null) {
      out.writeln('      detail: ${q(club.found.detail!)}');
    }
  }
  return out.toString();
}

/// One club as a file of its own: a map with the same keys as an entry of
/// the clubs list. This is what the clubs tree keeps, a file for each
/// website each club has been found at.
String encodeClub(Club club) {
  String q(String s) => jsonEncode(s);
  final out = StringBuffer()
    ..writeln('name: ${q(club.name)}')
    ..writeln('callsign: ${q(club.callsign)}')
    ..writeln('website: ${q(club.website.toString())}');
  if (club.city != null) out.writeln('city: ${q(club.city!)}');
  if (club.region != null) out.writeln('region: ${q(club.region!)}');
  if (club.country != null) out.writeln('country: ${q(club.country!)}');
  if (club.notes != null) out.writeln('notes: ${q(club.notes!)}');
  final day = club.found.on.toUtc().toIso8601String().substring(0, 10);
  out
    ..writeln('found:')
    ..writeln('  via: ${q(club.found.via)}')
    ..writeln('  on: ${q(day)}');
  if (club.found.detail != null) {
    out.writeln('  detail: ${q(club.found.detail!)}');
  }
  return out.toString();
}

/// The club in [yaml], a file made by [encodeClub]. [FormatException] if
/// it isn't one.
Club parseClub(String yaml) {
  final Object? document = loadYaml(yaml);
  if (document is! YamlMap) {
    throw const FormatException('A club file must be a map');
  }
  return _club(document);
}
