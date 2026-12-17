import 'package:guide_data/facts_tree.dart';
import 'package:guide_data/guide_data.dart';

import 'facts_writing.dart';
import 'ledger.dart';
import 'page.dart';
import 'placement.dart';
import 'repeater_tables.dart';

/// [text] split into rows and cells at [delimiter]: what a table copied out
/// of a web page pastes as (tabs), or a CSV (commas, with `"quoted, cells"`).
/// Blank lines are dropped; cells are trimmed.
List<List<String>> parseDelimited(String text, {String delimiter = '\t'}) {
  final rows = <List<String>>[];
  for (final line in text.split(RegExp(r'\r\n|\r|\n'))) {
    if (line.trim().isEmpty) continue;
    final cells = <String>[];
    final cell = StringBuffer();
    var quoted = false;
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (delimiter != '\t' && c == '"') {
        if (quoted && i + 1 < line.length && line[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = !quoted;
        }
      } else if (c == delimiter && !quoted) {
        cells.add(cell.toString().trim());
        cell.clear();
      } else {
        cell.write(c);
      }
    }
    cells.add(cell.toString().trim());
    rows.add(cells);
  }
  return rows;
}

/// What reading a pasted table came to.
class IngestReport {
  /// Lines that looked like rows, and lines that didn't (a title, "Page 1 of
  /// 3", a footer: fewer cells than the table has columns, by half).
  int rowLines = 0;
  int otherLines = 0;

  /// Rows that weren't a repeater (no frequency), and the repeaters made,
  /// once rows for the same one are joined.
  int rowsSkipped = 0;
  int repeaters = 0;
  int withInput = 0;
  int withTone = 0;
  int unwritable = 0;

  /// Of the repeaters with no callsign: matched to one another source
  /// gave, filed under their square, and put nowhere (not counted in
  /// [repeaters]).
  int inferred = 0;
  int unidentified = 0;
  int unplaced = 0;
}

/// Reads a table somebody gave us -- pasted from a page, or a file -- as
/// repeaters, and writes what it says to [tree] as the facts of [source].
///
/// **The facts are marked as copied**: their evidence says
/// [EvidenceHow.copied], and carries [sha256], the hash of the text that was
/// given to us, so each can be tied to the copy we keep and to nothing else.
/// That a person copied it, and we didn't fetch it, can matter.
///
/// This is for data that was read by a person and not fetched by us: a page
/// that a program mustn't read (its robots.txt says so) or can't (a
/// script-built table behind a login), looked at in a browser and copied. The
/// pages in [page] are what the facts are credited to, and [on] is when it
/// was read.
///
/// The columns are named by [headers], which are read as a table's headings
/// are -- `Callsign`, `Output`, `Input`, `PL`, `City`, `Mode` and the like --
/// so the same words that work on a page work here. Everything the table
/// reader does applies: tones and frequencies read strictly, the standard
/// offset assumed where none is given, what can't be placed noted in
/// [ledger]. A row with no callsign is put where [placer] says
/// ([writeRows]): under the callsign of the one repeater we know it to be,
/// or under its square.
IngestReport ingestTable(
  List<List<String>> lines, {
  required List<String> headers,
  required String source,
  required Uri page,
  required DateTime on,
  required FactsTree tree,
  required Ledger ledger,
  String? sha256,
  Placer? placer,
}) {
  final report = IngestReport();
  final rows = <List<String>>[];
  for (final cells in lines) {
    // A row has most of the columns; a title or a footer has one or two.
    if (cells.length * 2 < headers.length) {
      report.otherLines++;
    } else {
      rows.add(cells);
    }
  }
  report.rowLines = rows.length;

  final reading = readRepeaterTable(
    TableData(headers, rows),
    page: page,
    ledger: ledger,
  );
  report.rowsSkipped = reading.rowsSkipped;

  // Rows for the same repeater -- one callsign and output, on more than one
  // site, say -- are one repeater, as a scan joins them.
  final byKey = <String, RepeaterRow>{};
  for (final row in [...reading.repeaters, ...reading.unidentified]) {
    final key = rowKey(row);
    final known = byKey[key];
    if (known == null) {
      byKey[key] = row;
    } else {
      known.fillFrom(row);
    }
  }
  final evidence = [
    Evidence(
      url: page,
      retrievedAt: on,
      how: EvidenceHow.copied,
      sha256: sha256,
    ),
  ];
  final tally = writeRows(
    tree,
    source,
    [for (final row in byKey.values) (row, evidence)],
    placer: placer,
    ledger: ledger,
  );
  report
    ..repeaters = tally.written
    ..unwritable = tally.unwritable
    ..inferred = tally.inferred
    ..unidentified = tally.unidentified
    ..unplaced = tally.unplaced;
  for (final row in byKey.values) {
    if (row.callsign == null && placer == null) continue;
    if (row.inputHz != null) report.withInput++;
    if (row.accessTone != null) report.withTone++;
  }
  return report;
}
