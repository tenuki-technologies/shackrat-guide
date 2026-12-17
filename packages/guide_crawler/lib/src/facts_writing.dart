import 'dart:convert';

import 'package:guide_data/facts_tree.dart';
import 'package:guide_data/guide_data.dart';

import 'gazetteer.dart';
import 'ledger.dart';
import 'placement.dart';
import 'repeater_tables.dart';

/// What writing a source's repeaters came to.
class WriteTally {
  /// Written under a callsign the source gave.
  int named = 0;

  /// Written under a callsign we matched them to.
  int inferred = 0;

  /// Written under their square, with no callsign.
  int unidentified = 0;

  /// With no callsign, and nowhere to put them: no match, and no square.
  int unplaced = 0;

  /// That the facts refused (a callsign that isn't one, say).
  int unwritable = 0;

  int get written => named + inferred + unidentified;
}

/// The key a row of a source is joined to others by: its callsign and
/// output, or for one with no callsign its output, city and tone, so that
/// two such rows are one only if they say the same.
String rowKey(RepeaterRow row) {
  final call = row.callsign;
  if (call != null) return '$call|${row.outputHz}';
  final city = row.location?.city;
  final tone = row.accessTone;
  return '?|${row.outputHz}|${city == null ? '' : comparablePlace(city)}|'
      '${tone == null ? '' : jsonEncode(tone.toJson())}';
}

/// Gives [row] the state its pages' addresses name, if it says none and
/// they agree on one (`?state=Montana`): the page is that state's list,
/// so the row is in it. Not if the row puts itself in another country.
void _stateFromAddress(RepeaterRow row, List<Evidence> pages) {
  final at = row.location;
  if (at?.region != null) return;
  if (at?.country case final country? when country != 'US') return;
  final state = usStateFromAddresses([for (final page in pages) page.url]);
  if (state == null) return;
  row.location = Location(
    city: at?.city,
    region: state,
    country: 'US',
    latitude: at?.latitude,
    longitude: at?.longitude,
  );
}

/// Writes [rows], each with the pages it was read on, to [tree] as the
/// facts of [source]: the rows with a callsign as they are (and told to
/// [placer], so a row elsewhere with none can be matched to them), then
/// those without one where [placer] puts them -- under the callsign of
/// the one repeater they match, or under their square. A row that says no
/// state takes the one its pages' addresses agree on. What can't be put
/// anywhere, or could be more than one repeater, is noted in [ledger].
/// Without a [placer], rows with no callsign aren't written.
WriteTally writeRows(
  FactsTree tree,
  String source,
  Iterable<(RepeaterRow, List<Evidence>)> rows, {
  Placer? placer,
  required Ledger ledger,
}) {
  final tally = WriteTally();
  final name = normalizeSourceName(source);
  final named = <String>{};
  final pending = <(RepeaterRow, List<Evidence>)>[];
  for (final (row, pages) in rows) {
    _stateFromAddress(row, pages);
    if (row.callsign == null) {
      pending.add((row, pages));
      continue;
    }
    try {
      final facts = row.toFactsFrom(name, pages);
      tree.write(facts);
      placer?.know(facts);
      named.add(facts.relativePath);
      tally.named++;
    } on FormatException catch (e) {
      tally.unwritable++;
      ledger.note('unwritable-repeater', e.message, page: pages.first.url);
    }
  }

  final written = <String>{};
  for (final (row, pages) in pending) {
    final page = pages.first.url;
    final city = row.location?.city ?? 'no city';
    final placement = placer?.place(
      source: name,
      outputHz: row.outputHz,
      inputHz: row.inputHz,
      inputAssumed: row.inputAssumed,
      tone: row.accessTone,
      location: row.location,
      pages: pages,
    );
    if (placement == null || !placement.placed) {
      tally.unplaced++;
      ledger.note('unidentified-unplaced', city, page: page);
      continue;
    }
    if (placement.ambiguous.isNotEmpty) {
      ledger.note(
        'unidentified-ambiguous',
        city,
        page: page,
        example: placement.ambiguous.join(' '),
      );
    }
    try {
      final SourceFacts facts;
      if (placement.matched) {
        facts = row.toFactsFrom(
          name,
          pages,
          inferred: placement.callsign,
          inferredFrom: placement.from,
        );
        // The source names this repeater itself on another row: this one
        // says nothing that one doesn't own up to.
        if (named.contains(facts.relativePath)) {
          ledger.note('unidentified-beside-own', city, page: page);
          continue;
        }
      } else {
        facts = row.toFactsFrom(name, pages, grid: placement.square);
      }
      if (!written.add(facts.relativePath)) {
        // Two repeaters of one source with no callsign, on one output in
        // one square: they can't both have the one file.
        ledger.note('unidentified-collision', city, page: page);
        continue;
      }
      // Filed under its square before, it isn't any more, and it keeps
      // when it was first seen there.
      final before = placement.matched && placement.square != null
          ? row.toFactsFrom(name, pages, grid: placement.square).relativePath
          : null;
      final since = before == null ? null : tree.firstSeen(before);
      tree.write(since == null ? facts : facts.seenSince(since));
      if (placement.matched) {
        tally.inferred++;
        if (before != null) tree.delete(before);
      } else {
        tally.unidentified++;
      }
    } on FormatException catch (e) {
      tally.unwritable++;
      ledger.note('unwritable-repeater', e.message, page: page);
    }
  }
  return tally;
}
