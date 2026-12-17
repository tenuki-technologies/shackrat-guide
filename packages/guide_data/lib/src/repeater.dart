import 'evidence.dart';
import 'fields.dart';
import 'tone.dart';

/// What a repeater carries. Several at once is common (an analog FM
/// repeater with a DMR one beside it).
enum RepeaterMode { fm, dmr, dstar, fusion, p25, nxdn, other }

/// Whether a repeater is on the air, as its source says.
enum RepeaterStatus { operational, offline, unknown }

/// Where a repeater is. Every part is optional: a club page may give a
/// town and no coordinates, or the reverse.
class Location {
  const Location({
    this.city,
    this.region,
    this.country,
    this.latitude,
    this.longitude,
  });

  final String? city;

  /// A state, province or the like, as the source wrote it; or a US
  /// state's postal code where it came from the address of the page,
  /// which lists that state's repeaters (`?state=Montana`).
  final String? region;

  /// An ISO 3166-1 alpha-2 code: `US`, `CA`.
  final String? country;

  /// Decimal degrees, WGS 84.
  final double? latitude;
  final double? longitude;

  Map<String, dynamic> toJson() => {
    'city': ?city,
    'region': ?region,
    'country': ?country,
    'latitude': ?latitude,
    'longitude': ?longitude,
  };

  factory Location.fromJson(Map<String, dynamic> json) => Location(
    city: optionalString(json, 'city'),
    region: optionalString(json, 'region'),
    country: optionalString(json, 'country'),
    latitude: optionalDouble(json, 'latitude'),
    longitude: optionalDouble(json, 'longitude'),
  );
}

/// One repeater: what it is, where, and how to reach it, with the
/// evidence for each fact.
///
/// Frequencies are in hertz, as everywhere in ShackRat. The input is kept
/// as well as the output rather than an offset, since a source gives
/// either, and the offset follows ([offsetHz]).
///
/// A first draft. Not yet modelled: coverage, links and networks, hours
/// or schedules, and a repeater's owner claiming its entry (docs/GUIDE.md,
/// the open questions).
class Repeater {
  const Repeater({
    required this.id,
    required this.callsign,
    required this.outputHz,
    required this.inputHz,
    required this.modes,
    this.accessTone = const NoTone(),
    this.location,
    this.status = RepeaterStatus.unknown,
    this.owner,
    this.notes,
    this.evidence = const {},
  });

  /// The Guide's own name for it, which doesn't change when a fact about
  /// it does -- a repeater that moves frequency is the same repeater.
  final String id;

  final String callsign;

  /// What it transmits on: what a radio listens to.
  final int outputHz;

  /// What it listens on: what a radio transmits to it.
  final int inputHz;

  final Set<RepeaterMode> modes;

  /// The tone a radio sends to be repeated.
  final Tone accessTone;

  final Location? location;
  final RepeaterStatus status;

  /// The club or person that runs it, as its source names them.
  final String? owner;

  final String? notes;

  /// For each fact, where it was read, by the fact's name (see [facts]).
  final Map<String, List<Evidence>> evidence;

  /// Where the input is from the output: negative if the repeater listens
  /// below where it talks.
  int get offsetHz => inputHz - outputHz;

  /// The facts this entry states, by name: the ones [evidence] is keyed
  /// by. A fact it doesn't make (no location, no owner) isn't one.
  Set<String> get facts => {
    'callsign',
    'outputHz',
    'inputHz',
    'modes',
    if (accessTone is! NoTone) 'accessTone',
    if (location != null) 'location',
    if (status != RepeaterStatus.unknown) 'status',
    if (owner != null) 'owner',
  };

  /// The facts with nothing to show where they were read. An entry with
  /// any isn't published.
  Set<String> get untracedFacts => {
    for (final fact in facts)
      if (evidence[fact]?.isNotEmpty != true) fact,
  };

  Map<String, dynamic> toJson() => {
    'id': id,
    'callsign': callsign,
    'outputHz': outputHz,
    'inputHz': inputHz,
    'modes': [for (final mode in modes.toList()..sort(_byName)) mode.name],
    'accessTone': accessTone.toJson(),
    'location': ?location?.toJson(),
    'status': status.name,
    'owner': ?owner,
    'notes': ?notes,
    'evidence': {
      for (final fact in evidence.keys.toList()..sort())
        fact: [for (final e in evidence[fact]!) e.toJson()],
    },
  };

  static int _byName(Enum a, Enum b) => a.name.compareTo(b.name);

  factory Repeater.fromJson(Map<String, dynamic> json) {
    final modes = json['modes'];
    if (modes is! List || modes.any((m) => m is! String)) {
      throw FormatException('"modes" is missing, or not a list', json);
    }
    final evidence = json['evidence'];
    if (evidence != null && evidence is! Map<String, dynamic>) {
      throw FormatException('"evidence" is not an object', json);
    }
    return Repeater(
      id: requiredString(json, 'id'),
      callsign: requiredString(json, 'callsign'),
      outputHz: requiredInt(json, 'outputHz'),
      inputHz: requiredInt(json, 'inputHz'),
      modes: {
        for (final mode in modes)
          enumNamed(RepeaterMode.values, mode as String, 'mode'),
      },
      accessTone: json['accessTone'] == null
          ? const NoTone()
          : Tone.fromJson(requiredMap(json, 'accessTone')),
      location: json['location'] == null
          ? null
          : Location.fromJson(requiredMap(json, 'location')),
      status: json['status'] == null
          ? RepeaterStatus.unknown
          : enumNamed(
              RepeaterStatus.values,
              requiredString(json, 'status'),
              'status',
            ),
      owner: optionalString(json, 'owner'),
      notes: optionalString(json, 'notes'),
      evidence: {
        for (final entry
            in (evidence as Map<String, dynamic>? ?? const {}).entries)
          entry.key: [
            for (final e in requiredObjects(evidence!, entry.key))
              Evidence.fromJson(e),
          ],
      },
    );
  }
}
