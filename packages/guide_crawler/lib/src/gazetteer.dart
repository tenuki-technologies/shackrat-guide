import 'dart:io';

import 'package:guide_data/guide_data.dart';

/// The US states, the District and the territories, by name, to their
/// postal codes.
const _usStates = {
  'alabama': 'AL',
  'alaska': 'AK',
  'arizona': 'AZ',
  'arkansas': 'AR',
  'california': 'CA',
  'colorado': 'CO',
  'connecticut': 'CT',
  'delaware': 'DE',
  'district of columbia': 'DC',
  'florida': 'FL',
  'georgia': 'GA',
  'hawaii': 'HI',
  'idaho': 'ID',
  'illinois': 'IL',
  'indiana': 'IN',
  'iowa': 'IA',
  'kansas': 'KS',
  'kentucky': 'KY',
  'louisiana': 'LA',
  'maine': 'ME',
  'maryland': 'MD',
  'massachusetts': 'MA',
  'michigan': 'MI',
  'minnesota': 'MN',
  'mississippi': 'MS',
  'missouri': 'MO',
  'montana': 'MT',
  'nebraska': 'NE',
  'nevada': 'NV',
  'new hampshire': 'NH',
  'new jersey': 'NJ',
  'new mexico': 'NM',
  'new york': 'NY',
  'north carolina': 'NC',
  'north dakota': 'ND',
  'ohio': 'OH',
  'oklahoma': 'OK',
  'oregon': 'OR',
  'pennsylvania': 'PA',
  'rhode island': 'RI',
  'south carolina': 'SC',
  'south dakota': 'SD',
  'tennessee': 'TN',
  'texas': 'TX',
  'utah': 'UT',
  'vermont': 'VT',
  'virginia': 'VA',
  'washington': 'WA',
  'west virginia': 'WV',
  'wisconsin': 'WI',
  'wyoming': 'WY',
  'puerto rico': 'PR',
  'guam': 'GU',
  'us virgin islands': 'VI',
  'virgin islands': 'VI',
  'american samoa': 'AS',
  'northern mariana islands': 'MP',
};

final _codes = _usStates.values.toSet();

/// [text] as a US state's postal code, if it's one: `Virginia`, `VA`,
/// `va`, `Washington DC`. Null for anything else.
String? usStateCode(String text) {
  final words = text
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z ]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (words.length == 2 && _codes.contains(words.toUpperCase())) {
    return words.toUpperCase();
  }
  if (words == 'washington dc' || words == 'washington d c') return 'DC';
  return _usStates[words];
}

/// Words the Census writes after a place's name for what sort of place it
/// is ("Fredericksburg city", "Abanda CDP"), which a listing doesn't.
final _kinds = RegExp(
  r'\s+(city and borough|consolidated government|metro government|'
  r'unified government|metropolitan government|urban county|'
  r'municipality|city|town|township|village|borough|cdp|ccd|plantation|'
  r'gore|grant|location|purchase|comunidad|zona urbana)'
  r'(\s+\(balance\))?$',
);

/// Letters with accents, as the Census writes some names ("Cañon City",
/// "Española"), and listings mostly don't.
const _plainLetters = {
  'á': 'a',
  'à': 'a',
  'â': 'a',
  'ä': 'a',
  'ã': 'a',
  'é': 'e',
  'è': 'e',
  'ê': 'e',
  'ë': 'e',
  'í': 'i',
  'ì': 'i',
  'î': 'i',
  'ï': 'i',
  'ó': 'o',
  'ò': 'o',
  'ô': 'o',
  'ö': 'o',
  'õ': 'o',
  'ú': 'u',
  'ù': 'u',
  'û': 'u',
  'ü': 'u',
  'ñ': 'n',
  'ç': 'c',
};

/// [name] as places are compared: lower case, without accents, "St." and
/// "Mt." and "Ft." written out, and only letters and digits, a space
/// between words. "St. Louis" and "Saint Louis", "Mt Airy" and "Mount
/// Airy", "Cañon City" and "Canon City" are one place.
String comparablePlace(String name) {
  var s = ' ${name.toLowerCase().replaceAll('&', ' and ')} ';
  s = s.split('').map((c) => _plainLetters[c] ?? c).join();
  s = s.replaceAll(RegExp(r'[^a-z0-9]+'), ' ');
  s = s
      .replaceAll(' st ', ' saint ')
      .replaceAll(' ste ', ' sainte ')
      .replaceAll(' mt ', ' mount ')
      .replaceAll(' ft ', ' fort ')
      .replaceAll(' pt ', ' point ');
  return s.trim();
}

/// Where US places are, from the Census Bureau's Gazetteer files (public
/// domain): each place's name, its state and its internal point.
///
/// Read from a directory of the national files, unpacked: places
/// (`*_Gaz_place_national.txt`) and county subdivisions
/// (`*_Gaz_cousubs_national.txt`), the second for the towns and townships
/// of New England and the Midwest that aren't places. Tab-separated, with
/// a header row naming the columns; `USPS`, `NAME`, `INTPTLAT` and
/// `INTPTLONG` are the ones read, by name.
///
/// **Places come first.** A county subdivision's name is looked at only
/// for a name no place has: a state has a Lincoln city and many Lincoln
/// townships, and a listing's "Lincoln" is the city. (Read together, the
/// townships made Omaha, Lincoln and Duluth look ambiguous, 16 Oct 2026.)
class Gazetteer {
  Gazetteer._(this._places, this._subdivisions);

  /// By `ST|comparable name`, the squares the places, and the county
  /// subdivisions, of that name are in.
  final Map<String, Set<String>> _places;
  final Map<String, Set<String>> _subdivisions;

  int get length => {..._places.keys, ..._subdivisions.keys}.length;

  /// Every `.txt` Gazetteer file in [directory]: a county subdivisions file
  /// by `cousub` in its name, and any other as places.
  factory Gazetteer.load(Directory directory) {
    final places = <String, Set<String>>{};
    final subdivisions = <String, Set<String>>{};
    final files =
        directory
            .listSync()
            .whereType<File>()
            .where((f) => f.path.toLowerCase().endsWith('.txt'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    for (final file in files) {
      final name = file.uri.pathSegments.last.toLowerCase();
      _read(
        file.readAsLinesSync(),
        name.contains('cousub') ? subdivisions : places,
      );
    }
    return Gazetteer._(places, subdivisions);
  }

  /// From lines as Gazetteer files have them, header first: [places], and
  /// [subdivisions] for the county subdivisions.
  factory Gazetteer.fromLines(
    Iterable<String> places, {
    Iterable<String> subdivisions = const [],
  }) {
    final p = <String, Set<String>>{};
    final s = <String, Set<String>>{};
    _read(places, p);
    _read(subdivisions, s);
    return Gazetteer._(p, s);
  }

  static void _read(Iterable<String> lines, Map<String, Set<String>> into) {
    List<int>? at;
    for (final line in lines) {
      final f = [for (final cell in line.split('	')) cell.trim()];
      if (at == null) {
        at = [
          for (final name in const ['USPS', 'NAME', 'INTPTLAT', 'INTPTLONG'])
            f.indexOf(name),
        ];
        if (at.contains(-1)) return;
        continue;
      }
      if (f.length <= at.reduce((a, b) => a > b ? a : b)) continue;
      final lat = double.tryParse(f[at[2]]);
      final lon = double.tryParse(f[at[3]]);
      if (lat == null || lon == null) continue;
      final name = comparablePlace(
        f[at[1]].toLowerCase().replaceAll(_kinds, ''),
      );
      if (name.isEmpty) continue;
      (into['${f[at[0]]}|$name'] ??= {}).add(maidenhead(lat, lon));
    }
  }

  /// The square [city] in [state] (a postal code) is in, if the Gazetteer
  /// knows it and it's one square: a name two places in a state share,
  /// squares apart, says nothing.
  String? square(String city, String state) {
    final key = '${state.toUpperCase()}|${comparablePlace(city)}';
    final found = _places[key] ?? _subdivisions[key];
    return found != null && found.length == 1 ? found.single : null;
  }
}
