import 'dart:convert';

import 'package:yaml/yaml.dart';

import 'coordination.dart';
import 'evidence.dart';
import 'fields.dart';
import 'maidenhead.dart';
import 'repeater.dart';
import 'tone.dart';

/// A source's name as the facts tree keeps it: lower case, without a
/// leading `www.`, letters and digits with single dots or hyphens between
/// them. It becomes a file name, so anything else is refused -- a source
/// called `../x` mustn't be able to write outside the tree.
String normalizeSourceName(String source) {
  var name = source.trim().toLowerCase();
  if (name.startsWith('www.')) name = name.substring(4);
  if (!_sourceName.hasMatch(name)) {
    throw FormatException('"$source" is not a source name (a host name)');
  }
  return name;
}

final _sourceName = RegExp(r'^[a-z0-9]+([.-][a-z0-9]+)*$');
final _callsign = RegExp(r'^[A-Z0-9/]{3,12}$');

/// What **one source** says about **one repeater**: the assertions, and
/// the pages they were read from, and nothing else.
///
/// The facts tree keeps one of these per source per repeater
/// (`facts/<callsign>/<MHz>/<source>.yaml`), so that everything that came
/// from a source can be taken out by deleting its files. A published
/// repeater is made from many of them (docs/GUIDE.md, "The facts tree").
///
/// **Facts, not words**: a name, a number, a place; never a sentence from
/// the source's page. That's why there's nowhere here to put one.
///
/// What a repeater is called here is **what the source called it**: its
/// callsign and output frequency as that source gives them. Two sources
/// that disagree about either (a typo, a repeater that moved) make two
/// of these, and working out that they're one repeater is for whatever
/// compiles them, not for this.
///
/// **A source that gives no callsign** is either filed under a callsign we
/// inferred -- another source's, for the one repeater that fits, and
/// [callsignFrom] says whose -- or, where none fits or more than one does,
/// under the Maidenhead square it's in, [grid]
/// (`_unidentified/fm18/146.940/<source>.yaml`), until one does. The
/// callsign is what keeps one repeater one; without it, the same repeater
/// from two sources would be two (docs/GUIDE.md, "Repeaters with no
/// callsign").
class SourceFacts {
  SourceFacts({
    required String source,
    String? callsign,
    required this.outputHz,
    required this.pages,
    DateTime? firstSeen,
    String? grid,
    this.callsignFrom,
    this.inputHz,
    this.inputAssumed = false,
    this.modes,
    this.accessTone,
    this.location,
    this.status,
    this.owner,
    this.coordination,
  }) : source = normalizeSourceName(source),
       callsign = callsign?.trim().toUpperCase(),
       grid = grid == null ? null : _square(grid),
       firstSeen = (firstSeen ?? _earliest(pages))?.toUtc() {
    final call = this.callsign;
    if (call != null && !_callsign.hasMatch(call)) {
      throw FormatException('"$callsign" is not a callsign');
    }
    if (call == null && this.grid == null) {
      throw FormatException(
        '${_megahertz(outputHz)} from ${this.source} has neither a callsign '
        'nor a grid square to be filed under',
      );
    }
    if (callsignFrom != null && (call == null || callsignFrom!.isEmpty)) {
      throw FormatException(
        '$name from ${this.source}: an inferred callsign needs the callsign '
        'and the sources it came from',
      );
    }
    if (outputHz <= 0) {
      throw FormatException('$name: no such frequency, $outputHz');
    }
    if (pages.isEmpty) {
      throw FormatException(
        '$name ${_megahertz(outputHz)} from ${this.source} says '
        'nothing of where it was read',
      );
    }
    if (this.firstSeen!.isAfter(lastRead)) {
      throw FormatException(
        '$name ${_megahertz(outputHz)} from ${this.source} was first seen '
        'after it was last read',
      );
    }
  }

  static DateTime? _earliest(List<Evidence> pages) => pages.isEmpty
      ? null
      : pages.map((p) => p.retrievedAt).reduce((a, b) => a.isBefore(b) ? a : b);

  /// [text] as a square is written in the tree: `FM18`. A six-character
  /// locator isn't taken -- a listing's city is often only the nearest town
  /// to a hilltop site, so a subsquare (about 5 by 2.5 miles) would claim
  /// more than is known.
  static String _square(String text) {
    final square = text.trim();
    final upper = square.length == 4
        ? '${square.substring(0, 2).toUpperCase()}${square.substring(2)}'
        : square;
    if (!isGridSquare(upper)) {
      throw FormatException('"$text" is not a grid square (FM18)');
    }
    return upper;
  }

  /// The callsign, or where it is when there's none: for messages.
  String get name => callsign ?? 'unidentified in $grid';

  /// Who said it: a host name, as [normalizeSourceName] has it.
  final String source;

  /// The repeater's callsign, as this source gives it, in upper case; or as
  /// we inferred it, if [callsignFrom] says so; or null, if neither.
  final String? callsign;

  /// The Maidenhead square the repeater is in, from where the source puts
  /// it: what a repeater with no callsign is filed under.
  final String? grid;

  /// The sources whose facts gave [callsign], where this source gave none
  /// and we matched it to theirs: by output, state, and city or square,
  /// with no tone or input that disagrees. Null where the source gave the
  /// callsign itself.
  final List<String>? callsignFrom;

  /// Whether [callsign] is ours, and not the source's.
  bool get callsignInferred => callsignFrom != null;

  /// Where it transmits, in hertz, as this source gives it.
  final int outputHz;

  /// The pages these assertions were read from, and when: the address and
  /// the date, never the words.
  final List<Evidence> pages;

  /// When this source was first seen listing this repeater: kept when the
  /// file is written again (`FactsTree.write`), where [pages] say only the
  /// latest reading. Given none, the earliest of [pages]. Never null once
  /// made; nullable only so that the constructor can default it.
  final DateTime? firstSeen;

  /// When any of [pages] was last read.
  DateTime get lastRead =>
      pages.map((p) => p.retrievedAt).reduce((a, b) => a.isAfter(b) ? a : b);

  /// These facts, first seen at [when] if that's earlier: what a file
  /// written again keeps of the one before.
  SourceFacts seenSince(DateTime when) =>
      when.isBefore(firstSeen!) ? _copy(firstSeen: when) : this;

  // What the source asserts. Null is "doesn't say", which isn't the same
  // as saying it's none: `NoTone` is an open repeater.
  final int? inputHz;

  /// Whether [inputHz] is the band's standard offset assumed, not something
  /// the source said: a source that gives `+` or nothing at all about the
  /// offset (the ham convention: no offset given is the standard one).
  /// Another source that says it outright takes precedence.
  final bool inputAssumed;
  final Set<RepeaterMode>? modes;
  final Tone? accessTone;
  final Location? location;
  final RepeaterStatus? status;
  final String? owner;

  /// Whether its coordination has lapsed, if the source says.
  final Coordination? coordination;

  /// Where this belongs under the facts tree's root:
  /// `w0test/146.940/club.example.org.yaml`, or for a repeater with no
  /// callsign `_unidentified/fm18/146.940/club.example.org.yaml`. A callsign
  /// can't start with `_`, so the two never meet.
  String get relativePath => callsign == null
      ? '$unidentifiedDirectory/${grid!.toLowerCase()}/'
            '${_megahertz(outputHz)}/$source.yaml'
      : '${callsign!.toLowerCase().replaceAll('/', '-')}/'
            '${_megahertz(outputHz)}/$source.yaml';

  /// The directory of the tree that repeaters with no callsign are filed
  /// in, by square.
  static const unidentifiedDirectory = '_unidentified';

  /// These facts filed elsewhere: under [callsign], inferred from
  /// [callsignFrom], or with no callsign under [grid]. Everything the source
  /// said is as it was.
  SourceFacts filed({
    String? callsign,
    List<String>? callsignFrom,
    String? grid,
  }) => _copy(
    callsign: callsign,
    callsignFrom: callsignFrom,
    grid: grid,
    filing: true,
  );

  SourceFacts _copy({
    String? callsign,
    List<String>? callsignFrom,
    String? grid,
    bool filing = false,
    DateTime? firstSeen,
  }) => SourceFacts(
    source: source,
    callsign: filing ? callsign : this.callsign,
    callsignFrom: filing ? callsignFrom : this.callsignFrom,
    grid: filing ? grid : this.grid,
    firstSeen: firstSeen ?? this.firstSeen,
    outputHz: outputHz,
    pages: pages,
    inputHz: inputHz,
    inputAssumed: inputAssumed,
    modes: modes,
    accessTone: accessTone,
    location: location,
    status: status,
    owner: owner,
    coordination: coordination,
  );

  Map<String, dynamic> toJson() => {
    'source': source,
    'callsign': ?callsign,
    'callsignFrom': ?callsignFrom,
    'grid': ?grid,
    'outputHz': outputHz,
    'pages': [for (final page in pages) page.toJson()],
    'firstSeen': firstSeen!.toIso8601String(),
    'inputHz': ?inputHz,
    'inputAssumed': ?(inputAssumed ? true : null),
    'modes': ?modes == null
        ? null
        : [for (final mode in modes!.toList()..sort(_byName)) mode.name],
    'accessTone': ?accessTone?.toJson(),
    'location': ?location?.toJson(),
    'status': ?status?.name,
    'owner': ?owner,
    'coordination': ?coordination?.toJson(),
  };

  static int _byName(Enum a, Enum b) => a.name.compareTo(b.name);

  /// As the file has it. Values are written as JSON, which is also YAML,
  /// so nothing needs escaping by hand and a name that looks like a number
  /// stays text; and in a fixed order, so that reading a source again
  /// changes only what it said differently.
  String toYaml() {
    final out = StringBuffer();
    for (final entry in toJson().entries) {
      if (entry.key == 'pages') {
        out.writeln('pages:');
        for (final page in entry.value as List) {
          out.writeln('  - ${jsonEncode(page)}');
        }
      } else {
        out.writeln('${entry.key}: ${jsonEncode(entry.value)}');
      }
    }
    return out.toString();
  }

  /// The facts in [text], a file as [toYaml] writes it (or by hand).
  /// [FormatException] naming what's wrong.
  factory SourceFacts.fromYaml(String text) {
    final Object? document = loadYaml(text);
    if (document is! Map) {
      throw const FormatException('A source facts file must be a map');
    }
    return SourceFacts.fromJson(
      jsonDecode(jsonEncode(document)) as Map<String, dynamic>,
    );
  }

  factory SourceFacts.fromJson(Map<String, dynamic> json) {
    final modes = json['modes'];
    if (modes != null && (modes is! List || modes.any((m) => m is! String))) {
      throw FormatException('"modes" is not a list', json);
    }
    return SourceFacts(
      source: requiredString(json, 'source'),
      callsign: optionalString(json, 'callsign'),
      callsignFrom: switch (json['callsignFrom']) {
        null => null,
        final List<dynamic> from when from.every((s) => s is String) => [
          for (final s in from) s as String,
        ],
        _ => throw FormatException('"callsignFrom" is not a list', json),
      },
      grid: optionalString(json, 'grid'),
      outputHz: requiredInt(json, 'outputHz'),
      pages: [
        for (final page in requiredObjects(json, 'pages'))
          Evidence.fromJson(page),
      ],
      firstSeen: switch (json['firstSeen']) {
        null => null,
        final String text when DateTime.tryParse(text) != null =>
          DateTime.parse(text),
        _ => throw FormatException('"firstSeen" is not a date and time', json),
      },
      inputHz: json['inputHz'] == null ? null : requiredInt(json, 'inputHz'),
      inputAssumed: json['inputAssumed'] == true,
      modes: modes == null
          ? null
          : {
              for (final mode in modes as List)
                enumNamed(RepeaterMode.values, mode as String, 'mode'),
            },
      accessTone: json['accessTone'] == null
          ? null
          : Tone.fromJson(requiredMap(json, 'accessTone')),
      location: json['location'] == null
          ? null
          : Location.fromJson(requiredMap(json, 'location')),
      status: json['status'] == null
          ? null
          : enumNamed(
              RepeaterStatus.values,
              requiredString(json, 'status'),
              'status',
            ),
      owner: optionalString(json, 'owner'),
      coordination: json['coordination'] == null
          ? null
          : Coordination.fromJson(requiredMap(json, 'coordination')),
    );
  }
}

/// [hertz] in megahertz as repeaters are written, at least three decimals
/// and as many more as it needs: 147015000 is `147.015`, 146940000 is
/// `146.940`, 927137500 is `927.1375`. Whole numbers all the way, so no
/// floating point rounds a frequency into a neighbour.
String _megahertz(int hertz) {
  final whole = hertz ~/ 1000000;
  var fraction = (hertz % 1000000).toString().padLeft(6, '0');
  while (fraction.length > 3 && fraction.endsWith('0')) {
    fraction = fraction.substring(0, fraction.length - 1);
  }
  return '$whole.$fraction';
}
