import 'dart:convert';

import 'package:guide_data/facts_tree.dart';
import 'package:guide_data/guide_data.dart';

import 'gazetteer.dart';

/// What a source said of a repeater it gave no callsign for: what's
/// compared with the repeaters we know.
class _Said {
  _Said({
    required this.source,
    required this.outputHz,
    required this.inputHz,
    required this.inputAssumed,
    required this.tone,
    required this.city,
    required this.region,
    required this.square,
  });

  final String source;
  final int outputHz;
  final int? inputHz;
  final bool inputAssumed;
  final Tone? tone;

  /// As [comparablePlace] has it.
  final String? city;

  /// A US postal code.
  final String? region;
  final String? square;
}

/// Where a repeater with no callsign was put.
class Placement {
  const Placement._({
    this.callsign,
    this.from,
    this.square,
    this.ambiguous = const [],
  });

  /// The callsign it was matched to, and the sources that gave it.
  final String? callsign;
  final List<String>? from;

  /// The square it's in, if that could be told.
  final String? square;

  /// Where more than one repeater fit: their callsigns. None was chosen.
  final List<String> ambiguous;

  bool get matched => callsign != null;

  /// Whether it can be filed at all: matched, or with a square.
  bool get placed => matched || square != null;
}

/// Puts a repeater a source gives no callsign for where it belongs: **under
/// the callsign of the one repeater we know that it is**, or, where none is
/// or more than one could be, under the Maidenhead square it's in.
///
/// Without a callsign there's nothing that keeps one repeater one, and the
/// same repeater from two sources would be two; so before it's filed apart
/// it's matched against what other sources say. A known repeater fits
/// when it is from **another source** (one that gave the callsign itself,
/// not one we inferred) and:
///
/// - it has **the same output**, to the hertz, and is in **the same
///   state**;
/// - it is in **the same city**, or in **the same square with the same
///   tone** -- a square is 70 by 140 miles or so, and two repeaters on one
///   output in one square are what coordination keeps apart, but not
///   always, so the tone has to agree as well;
/// - and nothing disagrees: no other tone, and no other input where both
///   said one outright.
///
/// One callsign among the ones that fit is a match; two or more is none
/// (and says which). The state, where a fact doesn't give it, is the
/// source's: a state named in the page's address (`?state=Virginia`) or the
/// one region a coordinator serves ([sourceRegions]). The square is from
/// the fact's coordinates if it has them, or else its city in the
/// [gazetteer].
class Placer {
  Placer({this.gazetteer, Map<String, String> sourceRegions = const {}})
    : _sourceRegions = {
        for (final MapEntry(:key, :value) in sourceRegions.entries)
          normalizeSourceName(key): ?usStateCode(value),
      };

  final Gazetteer? gazetteer;
  final Map<String, String> _sourceRegions;

  /// By output, what we know with a callsign a source gave.
  final _known = <int, Map<String, ({String callsign, _Said said})>>{};

  /// Remembers [facts], if they name a repeater by a callsign their source
  /// gave, as one a repeater with none may be matched to.
  void know(SourceFacts facts) {
    final callsign = facts.callsign;
    if (callsign == null || facts.callsignInferred) return;
    (_known[facts.outputHz] ??= {})['${facts.source}|$callsign'] = (
      callsign: callsign,
      said: _saidOf(
        source: facts.source,
        outputHz: facts.outputHz,
        inputHz: facts.inputHz,
        inputAssumed: facts.inputAssumed,
        tone: facts.accessTone,
        location: facts.location,
        pages: facts.pages,
      ),
    );
  }

  /// Where a repeater [source] said these things of belongs.
  Placement place({
    required String source,
    required int outputHz,
    int? inputHz,
    bool inputAssumed = false,
    Tone? tone,
    Location? location,
    required List<Evidence> pages,
  }) {
    final said = _saidOf(
      source: normalizeSourceName(source),
      outputHz: outputHz,
      inputHz: inputHz,
      inputAssumed: inputAssumed,
      tone: tone,
      location: location,
      pages: pages,
    );
    final fits = <String, Set<String>>{};
    for (final known in (_known[outputHz] ?? const {}).values) {
      if (_fits(said, known.said)) {
        (fits[known.callsign] ??= {}).add(known.said.source);
      }
    }
    if (fits.length == 1) {
      return Placement._(
        callsign: fits.keys.single,
        from: fits.values.single.toList()..sort(),
        square: said.square,
      );
    }
    return Placement._(
      square: said.square,
      ambiguous: fits.keys.toList()..sort(),
    );
  }

  /// [facts], which have no callsign, placed again: what [place] says of
  /// what they say.
  Placement placeFacts(SourceFacts facts) => place(
    source: facts.source,
    outputHz: facts.outputHz,
    inputHz: facts.inputHz,
    inputAssumed: facts.inputAssumed,
    tone: facts.accessTone,
    location: facts.location,
    pages: facts.pages,
  );

  static bool _fits(_Said a, _Said b) {
    if (a.source == b.source) return false;
    if (a.region == null || a.region != b.region) return false;
    if (a.tone != null && b.tone != null && !_sameTone(a.tone!, b.tone!)) {
      return false;
    }
    if (a.inputHz != null &&
        b.inputHz != null &&
        !a.inputAssumed &&
        !b.inputAssumed &&
        a.inputHz != b.inputHz) {
      return false;
    }
    final sameCity = a.city != null && a.city == b.city;
    final sameSquareAndTone =
        a.square != null &&
        a.square == b.square &&
        a.tone != null &&
        b.tone != null;
    return sameCity || sameSquareAndTone;
  }

  static bool _sameTone(Tone a, Tone b) =>
      jsonEncode(a.toJson()) == jsonEncode(b.toJson());

  _Said _saidOf({
    required String source,
    required int outputHz,
    required int? inputHz,
    required bool inputAssumed,
    required Tone? tone,
    required Location? location,
    required List<Evidence> pages,
  }) {
    final region = _regionOf(source, location, pages);
    final city = location?.city;
    String? square;
    if (location?.latitude case final lat?) {
      if (location?.longitude case final lon?) {
        try {
          square = maidenhead(lat, lon);
        } on ArgumentError {
          square = null;
        }
      }
    }
    if (square == null && city != null && region != null) {
      square = gazetteer?.square(city, region);
    }
    return _Said(
      source: source,
      outputHz: outputHz,
      inputHz: inputHz,
      inputAssumed: inputAssumed,
      tone: tone,
      city: city == null || comparablePlace(city).isEmpty
          ? null
          : comparablePlace(city),
      region: region,
      square: square,
    );
  }

  /// The state a fact is in: its own, or its page's, or its source's.
  String? _regionOf(String source, Location? location, List<Evidence> pages) {
    if (location?.region case final region?) {
      if (usStateCode(region) case final code?) return code;
    }
    if (location?.country case final country? when country != 'US') {
      return null;
    }
    for (final page in pages) {
      for (final value in page.url.queryParameters.values) {
        if (usStateCode(value) case final code?) return code;
      }
    }
    return _sourceRegions[source];
  }

  /// Every repeater in [tree] with no callsign placed again, against all
  /// the repeaters with one: those that now match one are filed under its
  /// callsign, marked as inferred, and their file under the square goes.
  /// For when another source has given the callsign since, or the
  /// gazetteer has grown. A source that already files the same repeater
  /// under that callsign itself isn't given a second file for it.
  RevisitReport revisit(FactsTree tree) {
    final report = RevisitReport();
    final all = tree.readAll();
    all.forEach(know);
    final own = {
      for (final f in all)
        if (f.callsign != null && !f.callsignInferred) f.relativePath,
    };
    for (final facts in all) {
      if (facts.callsign != null) continue;
      report.looked++;
      final placement = placeFacts(facts);
      if (!placement.matched) {
        if (placement.ambiguous.isNotEmpty) report.ambiguous++;
        continue;
      }
      final filed = facts.filed(
        callsign: placement.callsign,
        callsignFrom: placement.from,
      );
      if (own.contains(filed.relativePath)) {
        report.besideOwn++;
        continue;
      }
      tree.write(filed);
      tree.delete(facts.relativePath);
      report.matched++;
    }
    return report;
  }
}

/// What placing the tree's repeaters with no callsign again came to.
class RevisitReport {
  int looked = 0;
  int matched = 0;
  int ambiguous = 0;

  /// Matched to a callsign its own source files a repeater under already.
  int besideOwn = 0;

  @override
  String toString() =>
      '$looked with no callsign: $matched matched to a callsign, '
      '$ambiguous could be more than one'
      '${besideOwn == 0 ? '' : ', $besideOwn beside their own source\'s'}';
}
