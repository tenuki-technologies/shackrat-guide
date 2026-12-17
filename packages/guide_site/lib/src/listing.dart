import 'dart:convert';

import 'package:guide_data/guide_data.dart';

/// The source a correction is filed under, in the facts tree beside the
/// sources the crawler read: `facts/<callsign>/<MHz>/community.yaml`. Not a
/// host name, so no site the crawler reads can be called it, and the
/// crawler never writes it, so a scan can't undo a correction
/// (docs/GUIDE.md, "Corrections").
const communitySource = 'community';

/// One value of a repeater's summary, and the source it was taken from.
class Stated<T> {
  const Stated(this.value, this.source, {this.disputed = false});

  final T value;

  /// The source it came from, as the facts tree names it.
  final String source;

  /// Whether another source says something else.
  final bool disputed;
}

/// One repeater as the site shows it: every source's facts about it, and a
/// summary of them.
///
/// **Nothing is merged into one record here**: the facts tree keeps what
/// each source said, and working out the published repeater from them is
/// the exporter's (not yet built). The summary is for reading, and says
/// which source each value came from: [communitySource] first, then the
/// source read most recently.
class Entry {
  Entry(this.key, Iterable<SourceFacts> sources)
    : sources = _ranked(sources.toList()) {
    if (this.sources.isEmpty) {
      throw ArgumentError('An entry needs a source: $key');
    }
  }

  /// Where it is in the facts tree, its file's directory: `w0tst/146.940`,
  /// or `_unidentified/fm18/146.940`. What its address on the site is made
  /// from.
  final String key;

  /// What each source says, ranked: [communitySource] first, then by when
  /// it was last read, most recent first.
  final List<SourceFacts> sources;

  /// The callsign, or null for a repeater none of its sources named.
  String? get callsign => sources.first.callsign;

  /// Whether the callsign is one we inferred, by every source that has it.
  bool get callsignInferred => sources.every((s) => s.callsignInferred);

  String? get grid => sources.first.grid;

  int get outputHz => sources.first.outputHz;

  /// The source named [communitySource], if a correction has been made.
  SourceFacts? get community =>
      sources.first.source == communitySource ? sources.first : null;

  /// The input: one a source states outright before one it assumed (the
  /// band's standard offset).
  late final Stated<int>? input = _pick(
    (s) => s.inputHz,
    weak: (s) => s.inputAssumed,
  );
  late final Stated<Tone>? accessTone = _pick((s) => s.accessTone);
  late final Stated<Set<RepeaterMode>>? modes = _pick(
    (s) => s.modes,
    key: (m) => (m.map((e) => e.name).toList()..sort()).join(','),
  );
  late final Stated<String>? city = _pick((s) => s.location?.city);
  late final Stated<String>? region = _pick((s) => s.location?.region);
  late final Stated<String>? country = _pick((s) => s.location?.country);
  late final Stated<RepeaterStatus>? status = _pick((s) => s.status);
  late final Stated<String>? owner = _pick((s) => s.owner);
  late final Stated<Coordination>? coordination = _pick((s) => s.coordination);

  /// When any of its pages was last read, or a correction made.
  DateTime get lastRead => _latest(sources.first);

  /// The first source's value of [get], by rank, and whether any other
  /// source says otherwise. A value [weak] says is a guess goes only where
  /// no source says it outright, and isn't counted as disagreeing.
  Stated<T>? _pick<T extends Object>(
    T? Function(SourceFacts) get, {
    bool Function(SourceFacts)? weak,
    String Function(T)? key,
  }) {
    final said = [
      for (final s in sources)
        if (get(s) case final T value)
          (value: value, source: s.source, weak: weak?.call(s) ?? false),
    ];
    if (said.isEmpty) return null;
    final strong = said.where((s) => !s.weak).toList();
    final counted = strong.isEmpty ? said : strong;
    final keyOf = key ?? _key;
    final first = counted.first;
    return Stated(
      first.value,
      first.source,
      disputed: counted.map((s) => keyOf(s.value)).toSet().length > 1,
    );
  }

  static String _key(Object value) => switch (value) {
    final Tone tone => jsonEncode(tone.toJson()),
    final Coordination c => jsonEncode(c.toJson()),
    final String text => text.trim().toLowerCase(),
    _ => value.toString(),
  };

  static List<SourceFacts> _ranked(List<SourceFacts> sources) {
    return sources..sort((a, b) {
      if (a.source == communitySource) return -1;
      if (b.source == communitySource) return 1;
      final byDate = _latest(b).compareTo(_latest(a));
      return byDate != 0 ? byDate : a.source.compareTo(b.source);
    });
  }

  static DateTime _latest(SourceFacts facts) => facts.pages
      .map((p) => p.retrievedAt)
      .reduce((a, b) => a.isAfter(b) ? a : b);
}

/// Every repeater in a facts tree, and finding them.
class Listing {
  Listing(Iterable<SourceFacts> facts) {
    final byKey = <String, List<SourceFacts>>{};
    for (final f in facts) {
      final path = f.relativePath;
      byKey
          .putIfAbsent(path.substring(0, path.lastIndexOf('/')), () => [])
          .add(f);
    }
    for (final entry in byKey.entries) {
      _entries[entry.key] = Entry(entry.key, entry.value);
    }
    _sorted = _entries.values.toList()..sort(_byCallsign);
  }

  final _entries = <String, Entry>{};
  late final List<Entry> _sorted;

  int get length => _entries.length;

  /// How many sources, the community included, the entries are made from.
  int get sourceCount => {
    for (final e in _sorted)
      for (final s in e.sources) s.source,
  }.length;

  /// The entry at [key], as [Entry.key] has it.
  Entry? operator [](String key) => _entries[key];

  /// The entries [query] finds, at most [limit], in callsign order:
  ///
  /// - a frequency (`146.94`, `146.940`, `444`) finds repeaters whose output
  ///   starts with it, in megahertz;
  /// - a callsign, or the start of one (`W0TST`, `W0T`), finds those;
  /// - anything else is looked for in the city, the state and the owner.
  List<Entry> search(String query, {int limit = 200}) {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final bool Function(Entry) matches;
    if (_frequency.hasMatch(q)) {
      final mhz = q.contains('.') ? q : '$q.';
      matches = (e) => _megahertz(e.outputHz).startsWith(mhz);
    } else if (_callsignish.hasMatch(q)) {
      final call = q.toUpperCase();
      matches = (e) => e.callsign?.startsWith(call) ?? false;
    } else {
      final words = q.toLowerCase().split(RegExp(r'\s+'));
      matches = (e) {
        final text = [
          e.city?.value,
          e.region?.value,
          e.owner?.value,
        ].whereType<String>().join(' ').toLowerCase();
        return words.every(text.contains);
      };
    }
    return _sorted.where(matches).take(limit).toList();
  }

  static int _byCallsign(Entry a, Entry b) {
    final call = (a.callsign ?? '~${a.key}').compareTo(
      b.callsign ?? '~${b.key}',
    );
    return call != 0 ? call : a.outputHz.compareTo(b.outputHz);
  }

  static final _frequency = RegExp(r'^\d{2,4}(\.\d{0,4})?$');

  /// A callsign or the start of one, from its digit on: `W0`, `KD0ABC`,
  /// `2E0ABC`. Two letters alone (`IA`) are a state, not a prefix.
  static final _callsignish = RegExp(
    r'^([A-Za-z]{1,2}|\d[A-Za-z])\d[A-Za-z]{0,4}$',
  );
}

/// [hertz] in megahertz as repeaters are written, at least three decimals:
/// `146.940`, `927.1375`. Whole numbers all the way.
String megahertz(int hertz) => _megahertz(hertz);

String _megahertz(int hertz) {
  final whole = hertz ~/ 1000000;
  var fraction = (hertz % 1000000).toString().padLeft(6, '0');
  while (fraction.length > 3 && fraction.endsWith('0')) {
    fraction = fraction.substring(0, fraction.length - 1);
  }
  return '$whole.$fraction';
}
