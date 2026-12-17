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
  'united states virgin islands': 'VI',
  'virgin islands': 'VI',
  'american samoa': 'AS',
  'northern mariana islands': 'MP',
  'commonwealth of the northern mariana islands': 'MP',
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

/// The US state the addresses of [pages] name in their query
/// (`?state=Montana`), if they all name one: a page that lists one
/// state's repeaters says so in its address. Null if none names a state,
/// or they name more than one.
String? usStateFromAddresses(Iterable<Uri> pages) {
  final states = {
    for (final page in pages)
      for (final value in page.queryParameters.values) ?usStateCode(value),
  };
  return states.length == 1 ? states.single : null;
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

/// Words listings shorten, written out wherever they stand.
const _abbreviations = {
  'st': 'saint',
  'ste': 'sainte',
  'mt': 'mount',
  'ft': 'fort',
  'pt': 'point',
  'mtn': 'mountain',
  'mtns': 'mountain',
  'pk': 'peak',
  // A landform's name, one or many, is one name: "Mtn" may be Caballo
  // Mountain or the Caballo Mountains, 200 miles apart (16 Dec 2026), and
  // one name for both makes them two squares, which says nothing.
  'mountains': 'mountain',
  'hills': 'hill',
  'peaks': 'peak',
  'knobs': 'knob',
  'buttes': 'butte',
  'spgs': 'springs',
  'sprgs': 'springs',
  'spg': 'springs',
  'sprg': 'springs',
  'hts': 'heights',
  'hgts': 'heights',
  'jct': 'junction',
  'lk': 'lake',
  'vly': 'valley',
  'bch': 'beach',
  'ctr': 'center',
  'crk': 'creek',
  'hbr': 'harbor',
  'int': 'international',
  'intl': 'international',
};

/// Compass points, written out only as a name's first word: "N Coventry"
/// is North Coventry, but an "E" later in a name may be anything.
const _leadingDirections = {
  'n': 'north',
  'no': 'north',
  's': 'south',
  'so': 'south',
  'e': 'east',
  'w': 'west',
};

/// [name] as places are compared: lower case, without accents, only
/// letters and digits with a space between words, the short forms
/// listings use written out ("St.", "Mt.", "Mtn", "Sprgs", a leading
/// "N."), "-borough" as "-boro", and a landform's plural as its singular
/// ("Mountains", "Hills"). "St. Louis" and "Saint Louis", "Mt Airy" and "Mount Airy",
/// "Cañon City" and "Canon City" are one place.
String comparablePlace(String name) {
  var s = name.toLowerCase().replaceAll('&', ' and ');
  s = s.split('').map((c) => _plainLetters[c] ?? c).join();
  s = s.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
  if (s.isEmpty) return s;
  final words = s.split(' ');
  return [
    for (var i = 0; i < words.length; i++)
      (i == 0 && words.length > 1 ? _leadingDirections[words[i]] : null) ??
          _abbreviations[words[i]] ??
          words[i].replaceFirst(RegExp(r'borough$'), 'boro'),
  ].join(' ');
}

/// [comparable] (as [comparablePlace] gives it) without its spaces, so
/// "De Motte" and "DeMotte", "Castledale" and "Castle Dale" are one name.
String _squashed(String comparable) => comparable.replaceAll(' ', '');

/// How many single-letter edits (a letter added, dropped or changed, or
/// two side by side swapped) turn [a] into [b], or `max + 1` once it's
/// more than [max].
int _distance(String a, String b, int max) {
  if ((a.length - b.length).abs() > max) return max + 1;
  var before = <int>[];
  var previous = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final current = List<int>.filled(b.length + 1, 0)..[0] = i;
    var best = current[0];
    for (var j = 1; j <= b.length; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      var d = [
        previous[j] + 1,
        current[j - 1] + 1,
        previous[j - 1] + cost,
      ].reduce((x, y) => x < y ? x : y);
      if (i > 1 &&
          j > 1 &&
          a.codeUnitAt(i - 1) == b.codeUnitAt(j - 2) &&
          a.codeUnitAt(i - 2) == b.codeUnitAt(j - 1) &&
          before[j - 2] + 1 < d) {
        d = before[j - 2] + 1;
      }
      current[j] = d;
      if (d < best) best = d;
    }
    if (best > max) return max + 1;
    before = previous;
    previous = current;
  }
  return previous[b.length];
}

/// Where US places are, from the Census Bureau's Gazetteer files (public
/// domain): each place's name, its state and its internal point.
///
/// Read from a directory of the national files, unpacked: places
/// (`*_Gaz_place_national.txt`) and county subdivisions
/// (`*_Gaz_cousubs_national.txt`), the second for the towns and townships
/// of New England and the Midwest that aren't places. A header row names
/// the columns; `USPS`, `NAME`, `INTPTLAT` and `INTPTLONG` are the ones
/// read, by name. The Census has separated them with tabs (to 2024) and
/// with `|` (2025); the header says which.
///
/// **Places come first.** A county subdivision's name is looked at only
/// for a name no place has: a state has a Lincoln city and many Lincoln
/// townships, and a listing's "Lincoln" is the city. (Read together, the
/// townships made Omaha, Lincoln and Duluth look ambiguous, 16 Oct 2026.)
///
/// **A name a listing wrote differently is still found** (16 Dec 2026),
/// trying each way in turn and stopping at the first that knows the name:
/// as written ("Mtn", "Sprgs" and a leading "N." written out, see
/// [comparablePlace]); without its spaces ("De Motte", DeMotte); a shorter
/// form of the Census's name ("Lexington" for Lexington-Fayette, "Boise"
/// for Boise City); one letter wrong, or two swapped ("Bismark", "Slt Lake
/// City", "Chruchill"), in a name of seven letters or more. A listing's "Mule Mtn/Bisbee" is each of
/// its parts, and found if they agree. Whichever finds it, a name that
/// leads to two squares leads nowhere.
///
/// **Then the USGS's names of features** (16 Dec 2026), for what isn't a
/// town: the national file of the Geographic Names Information System,
/// `DomesticNames_National.txt` (public domain), known by its header
/// (`feature_name`, `feature_class`, `state_name`, `prim_lat_dec`,
/// `prim_long_dec`). A repeater's listed site is often a peak ("Caballo
/// Mtn", "Mt. Greylock"), an island or a village too small to be a Census
/// place. Of its features, only those a point stands for ([_featureClasses]):
/// not a stream or a valley. They're tried, every way above, only when the
/// Census files know the name no way at all, so a town is the Census's.
class Gazetteer {
  Gazetteer._(this._places, this._subdivisions, [_Names? features])
    : _features = features ?? _Names();

  final _Names _places;
  final _Names _subdivisions;
  final _Names _features;

  int get length => {
    ..._places.exact.keys,
    ..._subdivisions.exact.keys,
    ..._features.exact.keys,
  }.length;

  /// Every `.txt` file in [directory]: the USGS's features by their header,
  /// a county subdivisions file by `cousub` in its name, and any other as
  /// places.
  factory Gazetteer.load(Directory directory) {
    final places = _Names();
    final subdivisions = _Names();
    final features = _Names();
    final files =
        directory
            .listSync()
            .whereType<File>()
            .where((f) => f.path.toLowerCase().endsWith('.txt'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    for (final file in files) {
      final name = file.uri.pathSegments.last.toLowerCase();
      final lines = file.readAsLinesSync();
      if (lines.isNotEmpty && lines.first.contains('feature_name')) {
        features.readFeatures(lines);
      } else {
        (name.contains('cousub') ? subdivisions : places).read(lines);
      }
    }
    return Gazetteer._(places, subdivisions, features);
  }

  /// From lines as Gazetteer files have them, header first: [places], and
  /// [subdivisions] for the county subdivisions; [features] as the USGS's
  /// file has them.
  factory Gazetteer.fromLines(
    Iterable<String> places, {
    Iterable<String> subdivisions = const [],
    Iterable<String> features = const [],
  }) => Gazetteer._(
    _Names()..read(places),
    _Names()..read(subdivisions),
    _Names()..readFeatures(features),
  );

  /// The square [city] in [state] (a postal code) is in, if the Gazetteer
  /// knows it and it's one square: a name two places in a state share,
  /// squares apart, says nothing.
  String? square(String city, String state) {
    final st = state.toUpperCase();
    final parts = city
        .split('/')
        .map(comparablePlace)
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return null;
    final whole = _find(parts.join(' '), st);
    if (whole != null || parts.length == 1) return _one(whole);
    final squares = <String>{};
    for (final part in parts) {
      final found = _find(part, st);
      if (found != null) squares.addAll(found);
    }
    return _one(squares.isEmpty ? null : squares);
  }

  static String? _one(Set<String>? squares) =>
      squares != null && squares.length == 1 ? squares.single : null;

  /// The squares of the first way of finding [name] in [state] that knows
  /// it, places before subdivisions at each; the USGS's features only if
  /// neither knows it any way.
  Set<String>? _find(String name, String state) {
    final ways = [
      (_Names n) => n.exact['$state|$name'],
      (_Names n) => n.squashed['$state|${_squashed(name)}'],
      (_Names n) => n.shorter['$state|$name'],
      (_Names n) => n.near(name, state),
    ];
    for (final way in ways) {
      final found = way(_places) ?? way(_subdivisions);
      if (found != null) return found;
    }
    for (final way in ways) {
      if (way(_features) case final found?) return found;
    }
    return null;
  }
}

/// The USGS's classes of feature a point stands for: where a repeater may
/// be, or the town or landmark a listing may name it by. Not a stream, a
/// valley, a canal or a bay, which run for miles.
const _featureClasses = {
  'Populated Place',
  'Civil',
  'Summit',
  'Ridge',
  'Range',
  'Pillar',
  'Cliff',
  'Crater',
  'Gap',
  'Bench',
  'Island',
  'Cape',
  'Beach',
  'Lake',
  'Reservoir',
  'Spring',
  'Flat',
  'Area',
  'Military',
};

/// One Gazetteer file's names, each by `ST|name`, to the squares places of
/// that name are in.
class _Names {
  /// As [comparablePlace] has the name.
  final exact = <String, Set<String>>{};

  /// Without its spaces.
  final squashed = <String, Set<String>>{};

  /// Shorter names the Census's stands for: the part before a hyphen
  /// ("lexington" for "Lexington-Fayette"), and a name without a last
  /// "City" or "Town" that's part of it ("boise" for "Boise City",
  /// "agawam" for "Agawam Town").
  final shorter = <String, Set<String>>{};

  /// By state, each name without its spaces, for [near].
  final byState = <String, Map<String, Set<String>>>{};

  void read(Iterable<String> lines) {
    List<int>? at;
    String? separator;
    for (final line in lines) {
      separator ??= line.contains('\t') ? '\t' : '|';
      final f = [for (final cell in line.split(separator)) cell.trim()];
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
      final state = f[at[0]];
      final raw = f[at[1]].toLowerCase().replaceAll(_kinds, '');
      final name = comparablePlace(raw);
      if (name.isEmpty) continue;
      final square = maidenhead(lat, lon);
      _add(state, name, square);
      for (final short in {
        if (raw.contains('-')) comparablePlace(raw.split('-').first),
        name.replaceFirst(RegExp(r' (city|town)$'), ''),
      }) {
        if (short.isNotEmpty && short != name) {
          (shorter['$state|$short'] ??= {}).add(square);
        }
      }
    }
  }

  /// From the USGS's file of features, header first: those of
  /// [_featureClasses], in a state or territory, with a place to stand.
  void readFeatures(Iterable<String> lines) {
    List<int>? at;
    for (final line in lines) {
      final f = [
        for (final cell in line.replaceAll('\uFEFF', '').split('|'))
          cell.trim(),
      ];
      if (at == null) {
        at = [
          for (final name in const [
            'state_name',
            'feature_name',
            'prim_lat_dec',
            'prim_long_dec',
            'feature_class',
          ])
            f.indexOf(name),
        ];
        if (at.contains(-1)) return;
        continue;
      }
      if (f.length <= at.reduce((a, b) => a > b ? a : b)) continue;
      if (!_featureClasses.contains(f[at[4]])) continue;
      final state = usStateCode(f[at[0]]);
      final lat = double.tryParse(f[at[2]]);
      final lon = double.tryParse(f[at[3]]);
      if (state == null || lat == null || lon == null) continue;
      if (lat == 0 && lon == 0) continue;
      final name = comparablePlace(f[at[1]]);
      if (name.isEmpty) continue;
      try {
        _add(state, name, maidenhead(lat, lon));
      } on ArgumentError {
        continue;
      }
    }
  }

  void _add(String state, String name, String square) {
    (exact['$state|$name'] ??= {}).add(square);
    (squashed['$state|${_squashed(name)}'] ??= {}).add(square);
    ((byState[state] ??= {})[_squashed(name)] ??= {}).add(square);
  }

  /// The squares of the names in [state] one edit from [name], if it's
  /// seven letters or more and any are. (At six, "Colora" was "Corona".)
  Set<String>? near(String name, String state) {
    final target = _squashed(name);
    if (target.length < 7) return null;
    final found = <String>{};
    for (final MapEntry(:key, :value) in (byState[state] ?? const {}).entries) {
      if (_distance(target, key, 1) <= 1) found.addAll(value);
    }
    return found.isEmpty ? null : found;
  }
}
