import 'package:guide_data/guide_data.dart';

import 'ledger.dart';
import 'standard_offsets.dart';
import 'page.dart';

/// A frequency in a cell, in hertz, and the sign after it if there was one
/// (`147.015+`). Whole numbers all the way, so no float rounds it into a
/// neighbour. Null if it isn't a frequency between 28 and 1300 MHz.
///
/// A trailing `O` is how some lists mark an odd split -- an offset that isn't
/// the band's standard one -- and [odd] says so: no sign, and the standard
/// offset is not what to assume for it.
({int hz, int? sign, bool odd})? parseMegahertz(String cell) {
  final m = RegExp(
    r'^\s*(\d{2,4})\.(\d{1,6})\s*(?:mhz)?\s*(?:([+-])|\(\s*([+-])\s*\)|(o))?\s*$',
    caseSensitive: false,
  ).firstMatch(cell);
  if (m == null) return null;
  final whole = int.parse(m.group(1)!);
  if (whole < 28 || whole > 1300) return null;
  final hz = whole * 1000000 + int.parse(m.group(2)!.padRight(6, '0'));
  final sign = m.group(3) ?? m.group(4);
  return (
    hz: hz,
    sign: sign == null ? null : (sign == '+' ? 1 : -1),
    odd: m.group(5) != null,
  );
}

/// What an offset cell says.
class OffsetReading {
  const OffsetReading({this.sign, this.hz, this.standard = false});

  /// +1 or -1, if it's given.
  final int? sign;

  /// The size, if it's given.
  final int? hz;

  /// "Standard", with no figure: the band's usual one, which isn't ours to
  /// assume.
  final bool standard;

  bool get signOnly => sign != null && hz == null;
}

/// An offset cell: `+`, `-`, `+0.6`, `-5`, `-5.0 MHz`, `+600 kHz`, `0`,
/// `std`. A figure with no unit is megahertz if it has a decimal point or
/// is 30 or less, and kilohertz otherwise. Null if it isn't one.
OffsetReading? parseOffset(String cell) {
  final text = cell.trim().toLowerCase();
  if (text == '+') return const OffsetReading(sign: 1);
  if (text == '-' || text == '–' || text == '−') {
    return const OffsetReading(sign: -1);
  }
  if (text == 'std' || text == 'standard') {
    return const OffsetReading(standard: true);
  }
  final m = RegExp(
    r'^([+-]|−)?\s*(\d+)(?:\.(\d+))?\s*(khz|mhz|k|m)?$',
  ).firstMatch(text);
  if (m == null) return null;
  final sign = m.group(1) == null ? null : (m.group(1) == '+' ? 1 : -1);
  final whole = int.parse(m.group(2)!);
  final fraction = m.group(3) ?? '';
  final unit = m.group(4);
  final megahertz = unit == 'mhz' || unit == 'm'
      ? true
      : unit == 'khz' || unit == 'k'
      ? false
      : (fraction.isNotEmpty || whole <= 30);
  if (megahertz) {
    if (fraction.length > 6) return null;
    return OffsetReading(
      sign: sign,
      hz: whole * 1000000 + int.parse(fraction.padRight(6, '0')),
    );
  }
  if (fraction.length > 3) return null;
  return OffsetReading(
    sign: sign,
    hz: whole * 1000 + int.parse(fraction.padRight(3, '0')),
  );
}

/// What a tone cell comes to.
sealed class ToneReading {
  const ToneReading();
}

/// A tone, or the plain statement that there's none.
class ToneFound extends ToneReading {
  const ToneFound(this.tone);
  final Tone tone;
}

/// Nothing in the cell, or a dash: not said.
class ToneBlank extends ToneReading {
  const ToneBlank();
}

/// Something that isn't a tone we know, or isn't one standard value: not
/// guessed at.
class ToneUnclear extends ToneReading {
  const ToneUnclear();
}

/// The CTCSS tones a repeater may use, in hertz (the owner's list, 12 Oct
/// 2026): a number is a CTCSS tone only if it's one of these. The extended
/// tones some radios offer (159.8, 165.5, 171.3 and the like) aren't
/// repeater tones and aren't taken.
final _ctcss = <double>{
  67.0, 69.3, 71.9, 74.4, 77.0, 79.7, 82.5, 85.4, 88.5, 91.5, //
  94.8, 97.4, 100.0, 103.5, 107.2, 110.9, 114.8, 118.8, 123.0, 127.3,
  131.8, 136.5, 141.3, 146.2, 151.4, 156.7, 162.2, 167.9, 173.8, 179.9,
  186.2, 192.8, 203.5, 206.5, 210.7, 218.1, 225.7, 229.1, 233.6, 241.8,
  250.3, 254.1,
};

/// The DCS codes a repeater may use (the owner's list, 12 Oct 2026), as the
/// digits are read: 023 is 23.
final _dcs = <int>{
  23, 25, 26, 31, 32, 36, 43, 47, 51, 53, 54, 65, 71, 72, 73, 74, 114, //
  115, 116, 122, 125, 131, 132, 134, 143, 145, 152, 155, 156, 162, 165,
  172, 174, 205, 212, 223, 225, 226, 243, 244, 245, 246, 251, 252, 255,
  261, 263, 265, 266, 271, 274, 306, 311, 315, 325, 331, 332, 343, 346,
  351, 356, 364, 365, 371, 411, 412, 413, 423, 431, 432, 445, 446, 452,
  454, 455, 462, 464, 465, 466, 503, 506, 516, 523, 526, 532, 546, 565,
  606, 612, 624, 627, 631, 632, 654, 662, 664, 703, 712, 723, 731, 732,
  734, 743, 754,
};

ToneReading readTone(String cell) {
  final text = cell.trim().toLowerCase();
  if (text.isEmpty || const {'-', '–', '—', 'n/a', '?', 'na'}.contains(text)) {
    return const ToneBlank();
  }
  // "(Private)" and "(Closed)": who may use it, not a tone; not said.
  if (RegExp(r'^\(\s*(private|closed|restricted)\s*\)$').hasMatch(text)) {
    return const ToneBlank();
  }
  // A DMR colour code after a tone ("100.0 CC:1") is not the tone, and isn't
  // modelled: the tone before it is read.
  final withColour = RegExp(
    r'^(.*?)\s+(?:cc|color code|colour code)\s*:?\s*\d+$',
  ).firstMatch(text);
  if (withColour != null && withColour.group(1)!.isNotEmpty) {
    return readTone(withColour.group(1)!);
  }
  if (const {
    'none',
    'csq',
    'carrier',
    'no tone',
    'open',
    // "O": open, as a coordinator's access column has it.
    'o',
    'off',
    'tone off',
    // A tone of zero hertz is no tone.
    '0',
    '0.0',
  }.contains(text)) {
    return const ToneFound(NoTone());
  }
  // DCS: D023, DCS 023, 023 DCS, 023N.
  final dcs =
      RegExp(r'^(?:dcs|d)\s*:?\s*0?(\d{2,3})\s*[ni]?$').firstMatch(text) ??
      RegExp(r'^0?(\d{2,3})\s*[ni]?\s*dcs$').firstMatch(text);
  if (dcs != null) {
    final code = int.parse(dcs.group(1)!);
    return _dcs.contains(code) ? ToneFound(Dcs(code)) : const ToneUnclear();
  }
  // CTCSS: 100.0, 100, PL 100.0, 100.0 Hz.
  final tone = RegExp(
    r'^(?:pl|ctcss|tone)?\s*(\d{2,3}(?:\.\d)?)\s*(?:hz|pl|ctcss)?$',
  ).firstMatch(text);
  if (tone != null) {
    final hz = double.parse(tone.group(1)!);
    return _ctcss.contains(hz) ? ToneFound(Ctcss(hz)) : const ToneUnclear();
  }
  return const ToneUnclear();
}

/// The modes named in a cell, and the words in it that weren't modes.
({Set<RepeaterMode> modes, List<String> unknown}) parseModes(String cell) {
  final modes = <RepeaterMode>{};
  final unknown = <String>[];
  for (final word in cell.toLowerCase().split(RegExp(r'[,/;|\s]+'))) {
    if (word.isEmpty || const {'and', '&', '-', '+'}.contains(word)) continue;
    final mode = switch (word) {
      'fm' || 'analog' || 'analogue' || 'nfm' => RepeaterMode.fm,
      'dmr' || 'mototrbo' => RepeaterMode.dmr,
      'd-star' || 'dstar' => RepeaterMode.dstar,
      'c4fm' || 'fusion' || 'ysf' || 'system-fusion' => RepeaterMode.fusion,
      'p25' || 'p-25' => RepeaterMode.p25,
      'nxdn' => RepeaterMode.nxdn,
      _ => null,
    };
    if (mode == null) {
      unknown.add(word);
    } else {
      modes.add(mode);
    }
  }
  return (modes: modes, unknown: unknown);
}

/// A status cell, or null if it isn't clearly either.
RepeaterStatus? parseStatus(String cell) {
  final text = cell.toLowerCase();
  // A hedge isn't a status: "suspected off the air" says it isn't known.
  if (RegExp(
    r'suspect|possibl|probabl|maybe|\bmay\b|unknown|proposed|planned|under construction|de-?coordinated',
  ).hasMatch(text)) {
    return null;
  }
  if (RegExp(
    r'off[- ]?(the[- ])?air|down|inactive|offline|inop|not operational',
  ).hasMatch(text)) {
    return RepeaterStatus.offline;
  }
  if (RegExp(
    r'on[- ]?(the[- ])?air|operational|active|\bup\b',
  ).hasMatch(text)) {
    return RepeaterStatus.operational;
  }
  return null;
}

/// The callsign in a cell, upper case, or null: `W0TEST`, `VE3ABC`,
/// `4U1ITU`, the first one if there are several words.
String? parseCallsign(String cell) {
  final m = RegExp(
    r'\b([A-Z]{1,2}\d[A-Z]{1,4}|\d[A-Z]\d[A-Z]{1,3})\b',
  ).firstMatch(cell.toUpperCase());
  return m?.group(1);
}

/// The first frequency in a cell that has other things in it -- `145.25
/// K4JS`, `147.015+ (DMR)` -- and the sign after it if there is one. Null if
/// there's none, or it isn't between 28 and 1300 MHz.
({int hz, int? sign, bool odd})? findMegahertz(String text) {
  final m = RegExp(
    r'(?<![\d.])(\d{2,4}\.\d{1,6})\s*(?:mhz)?\s*(?:([+-])|\(\s*([+-])\s*\))?',
    caseSensitive: false,
  ).firstMatch(text);
  if (m == null) return null;
  return parseMegahertz('${m.group(1)}${m.group(2) ?? m.group(3) ?? ''}');
}

/// The callsign in a cell once its frequency is taken out of it.
String? _callsignBeside(String text) {
  final m = RegExp(
    r'(?<![\d.])(\d{2,4}\.\d{1,6})\s*(?:mhz)?\s*([+-])?',
    caseSensitive: false,
  ).firstMatch(text);
  final rest = m == null ? text : text.replaceRange(m.start, m.end, ' ');
  return parseCallsign(rest);
}

enum _Field {
  callsign,
  output,
  input,
  offset,
  tone,
  mode,
  city,
  region,
  status,
  owner,

  /// When the coordination lapses or lapsed.
  expiry,

  /// A cell of `key: value` pairs and flags.
  attributes,
  personal,
  none,
}

/// Which field a column heading means, if it clearly means one.
_Field _classify(String header) {
  final h = header
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9+/]+'), ' ')
      .trim();
  if (h.isEmpty) return _Field.none;
  bool has(String pattern) => RegExp(pattern).hasMatch(h);
  if (has(r'\b(expired|expires|expiry|expiration)\b')) return _Field.expiry;
  if (has(r'\b(attributes|features|options)\b')) return _Field.attributes;
  if (has(
    r'\b(sponsor|owner|club|affiliation|organi[sz]ation|association)\b'
    r'|\bcoordinated (to|by|for)\b',
  )) {
    return _Field.owner;
  }
  if (has(
    r'\b(trustee|contact|sysop|keeper|licensee|phone|e ?mail|address|street|name)\b',
  )) {
    return _Field.personal;
  }
  if (has(r'\bcall( ?sign)?s?\b')) return _Field.callsign;
  // `Rx Freq` and `Tx Freq` are the repeater's own, as a coordinator's
  // list gives them: it receives on its input and transmits on its output.
  if (has(r'\b(rx|receive)\b.*\b(freq|frequency)\b')) return _Field.input;
  if (has(r'\b(tx|transmit)\b.*\b(freq|frequency)\b')) return _Field.output;
  // The tone is the one a radio sends to the repeater: its receive tone.
  if (has(r'\b(pl|ctcss|dcs|tone|tsq|cg|access|acc|ac)\b')) {
    return has(r'\b(out|output|down|downlink|tx|transmit)\b')
        ? _Field.none
        : _Field.tone;
  }
  final hasIn = has(r'\b(input|in|uplink)\b');
  final hasOut = has(r'\b(output|out|downlink)\b');
  if (hasIn && hasOut) return _Field.none;
  if (hasIn) return _Field.input;
  if (hasOut || has(r'^(freq|frequency)\b|\bfrequency\b|^mhz$')) {
    return _Field.output;
  }
  if (has(r'\b(offset|shift|split)\b') || RegExp(r'^[+/ ]+$').hasMatch(h)) {
    return _Field.offset;
  }
  if (has(r'\b(modes?|emissions?)\b')) return _Field.mode;
  if (has(r'\b(city|town|location|qth|locale|community)\b')) return _Field.city;
  if (has(r'^(st|state|prov|province)$')) return _Field.region;
  if (has(r'\bstatus\b')) return _Field.status;
  return _Field.none;
}

/// One repeater as a table row gave it: what the row says, and no more.
class RepeaterRow {
  RepeaterRow({
    this.callsign,
    required this.outputHz,
    this.inputHz,
    this.modes,
    this.accessTone,
    this.location,
    this.status,
    this.owner,
    this.coordination,
  });

  /// Null for a row that gives none ("Unknown", or blank): a repeater that
  /// is placed by what else it says ([Placer]).
  final String? callsign;
  final int outputHz;
  int? inputHz;

  /// Whether [inputHz] is the band's standard offset assumed, because the
  /// row said only `+` or `-`, or nothing: see [standardOffsetHz].
  bool inputAssumed = false;
  Set<RepeaterMode>? modes;
  Tone? accessTone;
  Location? location;
  RepeaterStatus? status;
  String? owner;
  Coordination? coordination;

  /// A website the row links to from its owner (or website) column: the
  /// owner's own, as the page gives it. Not a fact the tree keeps; it's what
  /// the club finder joins to the licence records by callsign.
  Uri? ownerUrl;

  /// As a source's facts, from [page] read at [fetchedAt].
  SourceFacts toFacts({
    required String site,
    required Uri page,
    required DateTime fetchedAt,
  }) => toFactsFrom(site, [Evidence(url: page, retrievedAt: fetchedAt)]);

  /// As a source's facts, from every page it was read on. A row with no
  /// callsign is filed under [grid], or under the callsign it was matched
  /// to, [inferred], with [inferredFrom] the sources that gave it.
  SourceFacts toFactsFrom(
    String site,
    List<Evidence> pages, {
    String? grid,
    String? inferred,
    List<String>? inferredFrom,
  }) => SourceFacts(
    source: site,
    callsign: callsign ?? inferred,
    callsignFrom: callsign == null ? inferredFrom : null,
    grid: grid,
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

  /// Takes from [other] -- the same repeater, from another row or page of
  /// the same site -- what this one doesn't say. What it does say stays.
  void fillFrom(RepeaterRow other) {
    // What a row says outright beats what another only let us assume.
    if (inputHz == null ||
        (inputAssumed && other.inputHz != null && !other.inputAssumed)) {
      inputHz = other.inputHz;
      inputAssumed = other.inputAssumed;
    }
    modes ??= other.modes;
    accessTone ??= other.accessTone;
    location ??= other.location;
    status ??= other.status;
    owner ??= other.owner;
    coordination ??= other.coordination;
    ownerUrl ??= other.ownerUrl;
  }
}

/// What reading a table came to.
class TableReading {
  const TableReading(
    this.repeaters, {
    this.unidentified = const [],
    this.rowsSkipped = 0,
  });

  /// The rows with a callsign.
  final List<RepeaterRow> repeaters;

  /// The rows with an output and no callsign ("Unknown", or blank), with
  /// what else they said: to be placed by it ([Placer]), not dropped.
  final List<RepeaterRow> unidentified;

  /// Rows with no frequency we could read.
  final int rowsSkipped;
}

/// Reads [table] as a list of repeaters if it is one: a table with a
/// column of output frequencies and one of callsigns. Anything it meets
/// and can't put in a field goes in [ledger]; a table that isn't a repeater
/// list is noted as one that isn't, with its headings.
TableReading readRepeaterTable(
  TableData table, {
  required Uri page,
  required Ledger ledger,
}) {
  // One column is a menu or a list of names, not a table of repeaters.
  if (table.headers.length < 2) return const TableReading([]);

  final fields = [for (final h in table.headers) _classify(h)];

  // Where a heading doesn't say, the values do: a column that is mostly
  // frequencies is the output; one that is mostly callsigns is the call.
  List<String> valuesAt(int i) => [
    for (final row in table.rows)
      if (i < row.length && row[i].isNotEmpty) row[i],
  ];
  bool mostly(int i, bool Function(String) test, {double at = 0.7}) {
    final values = valuesAt(i);
    return values.length >= 2 &&
        values.where(test).length / values.length >= at;
  }

  // A column called "Input" that holds only `+` and `-` is the offset's
  // direction, not a frequency.
  for (var i = 0; i < fields.length; i++) {
    if (fields[i] == _Field.input &&
        mostly(i, (v) => parseOffset(v)?.signOnly ?? false)) {
      fields[i] = _Field.offset;
    }
  }

  final col = <_Field, int>{};
  for (var i = 0; i < fields.length; i++) {
    col.putIfAbsent(fields[i], () => i);
  }

  String headings() =>
      table.headers.where((h) => h.isNotEmpty).take(8).join(' | ');

  // Columns of `key: value, flag` cells, by their heading or by what's in
  // them, are claimed first: a `tone: 118.8` in one is no frequency column.
  final keyValue = RegExp(r'[A-Za-z][A-Za-z ]*:\s*\S');
  for (var i = 0; i < fields.length; i++) {
    if (fields[i] == _Field.none && mostly(i, keyValue.hasMatch, at: 0.5)) {
      fields[i] = _Field.attributes;
    }
  }
  final attributeColumns = [
    for (var i = 0; i < fields.length; i++)
      if (fields[i] == _Field.attributes) i,
  ];

  // Whether an expiry column's heading is in the past tense.
  final expiryPast = <int, bool>{
    for (var i = 0; i < fields.length; i++)
      if (fields[i] == _Field.expiry)
        i: table.headers[i].toLowerCase().contains('expired'),
  };

  // A cell that holds both -- `145.25 K4JS` -- is one column doing two
  // jobs.
  var combined = false;
  if (!col.containsKey(_Field.output)) {
    for (var i = 0; i < fields.length; i++) {
      if (fields[i] != _Field.none) continue;
      if (!mostly(i, (v) => findMegahertz(v) != null)) continue;
      col[_Field.output] = i;
      fields[i] = _Field.output;
      combined =
          !col.containsKey(_Field.callsign) &&
          mostly(i, (v) => _callsignBeside(v) != null);
      break;
    }
  }
  if (!col.containsKey(_Field.callsign) && !combined) {
    for (var i = 0; i < fields.length; i++) {
      if (fields[i] != _Field.none) continue;
      if (!mostly(i, (v) => v.length <= 12 && parseCallsign(v) != null)) {
        continue;
      }
      col[_Field.callsign] = i;
      fields[i] = _Field.callsign;
      break;
    }
  }

  if (!col.containsKey(_Field.output)) {
    ledger.note('other-table', headings(), page: page);
    return const TableReading([]);
  }
  if (!col.containsKey(_Field.callsign) && !combined) {
    ledger.note('frequency-table-without-callsign', headings(), page: page);
    return const TableReading([]);
  }

  String cell(List<String> row, _Field field) {
    final i = col[field];
    return i == null || i >= row.length ? '' : row[i];
  }

  // Columns that fit no field: noted by their heading, with a few values.
  for (var i = 0; i < table.headers.length; i++) {
    final field = fields[i];
    final header = table.headers[i];
    if (header.isEmpty) continue;
    final values = [
      for (final row in table.rows)
        if (i < row.length && row[i].isNotEmpty) row[i],
    ];
    if (field == _Field.personal) {
      ledger.note('personal-column', header, page: page);
    } else if (field == _Field.none && values.isNotEmpty) {
      final average =
          values.fold<int>(0, (a, v) => a + v.length) / values.length;
      if (average > 40) {
        ledger.note('prose-column', header, page: page);
      } else {
        for (final v in values.take(3)) {
          ledger.note('table-column', header, page: page, example: v);
        }
      }
    }
  }

  // The columns whose links are the owner's website: the owner's, or one
  // headed as a website.
  final linkColumns = [
    for (var i = 0; i < table.headers.length; i++)
      if (fields[i] == _Field.owner ||
          RegExp(
            r'^(web ?site|web|url|link|site|homepage)$',
            caseSensitive: false,
          ).hasMatch(table.headers[i].trim()))
        i,
  ];

  final repeaters = <RepeaterRow>[];
  final unidentified = <RepeaterRow>[];
  var skipped = 0;
  for (var n = 0; n < table.rows.length; n++) {
    final row = table.rows[n];
    final outputText = cell(row, _Field.output);
    final callsign = combined
        ? _callsignBeside(outputText)
        : parseCallsign(cell(row, _Field.callsign));
    final frequency = combined
        ? findMegahertz(outputText)
        : parseMegahertz(outputText);
    if (frequency == null) {
      skipped++;
      if (callsign != null && outputText.isNotEmpty) {
        ledger.note(
          'unparsed-value',
          'frequency',
          page: page,
          example: outputText,
        );
      }
      continue;
    }
    final r = RepeaterRow(callsign: callsign, outputHz: frequency.hz);
    for (final i in linkColumns) {
      r.ownerUrl ??= table.linkAt(n, i);
    }

    // Each mapped column. The input comes before the offset, so a column
    // that gives the input outright is used and the offset isn't.
    for (final field in _columnOrder) {
      if (!col.containsKey(field)) continue;
      _apply(
        r,
        field,
        cell(row, field),
        page,
        ledger,
        pastExpiry: expiryPast[col[field]] ?? false,
      );
    }

    // `key: value, key: value, flag` cells: what they say, field by field.
    for (final i in attributeColumns) {
      if (i < row.length) _applyAttributes(r, row[i], page, ledger);
    }

    // Nothing said where it listens: a sign after the frequency, or
    // nothing, is the band's standard offset (the ham convention). Not where
    // the row did say, in a cell we couldn't read: that's not "nothing".
    if (r.inputHz == null &&
        frequency.odd &&
        cell(row, _Field.offset).isEmpty &&
        cell(row, _Field.input).isEmpty) {
      // Marked as an odd split: the standard offset is just what it isn't.
      ledger.note(
        'offset-odd',
        'an odd split, with no input given',
        page: page,
      );
    } else if (r.inputHz == null &&
        cell(row, _Field.offset).isEmpty &&
        cell(row, _Field.input).isEmpty) {
      _assumeOffset(
        r,
        frequency.sign,
        frequency.sign == null
            ? 'no offset given'
            : 'a sign after the frequency, with no size',
        page,
        ledger,
        example: frequency.sign == null
            ? null
            : (frequency.sign == 1 ? '+' : '-'),
      );
    }

    (callsign == null ? unidentified : repeaters).add(r);
  }
  return TableReading(
    repeaters,
    unidentified: unidentified,
    rowsSkipped: skipped,
  );
}

/// The columns, in the order they're applied: the input before the offset.
const _columnOrder = [
  _Field.input,
  _Field.offset,
  _Field.tone,
  _Field.mode,
  _Field.city,
  _Field.region,
  _Field.status,
  _Field.owner,
  _Field.expiry,
];

/// Puts what [text] says for [field] into [r], noting in [ledger] what it
/// can't place.
void _apply(
  RepeaterRow r,
  _Field field,
  String text,
  Uri page,
  Ledger ledger, {
  bool pastExpiry = false,
}) {
  if (text.isEmpty) return;
  void unparsed(String label) =>
      ledger.note('unparsed-value', label, page: page, example: text);
  switch (field) {
    case _Field.input:
      final input = parseMegahertz(text);
      if (input == null) {
        unparsed('input frequency');
      } else {
        r.inputHz ??= input.hz;
      }
    case _Field.offset:
      if (r.inputHz != null) return;
      final offset = parseOffset(text);
      if (offset == null) {
        unparsed('offset');
      } else if (offset.standard) {
        _assumeOffset(
          r,
          null,
          'the standard offset, by name',
          page,
          ledger,
          example: text,
        );
      } else if (offset.signOnly) {
        _assumeOffset(
          r,
          offset.sign,
          'a sign with no size',
          page,
          ledger,
          example: text,
        );
      } else if (offset.sign == null && offset.hz != 0) {
        // A size with no direction: the band plan's direction, if the size
        // is the band's usual one; else not a guess to make.
        final standard = standardOffsetHz(r.outputHz);
        if (standard != null && standard.abs() == offset.hz) {
          r.inputHz = r.outputHz + standard;
          r.inputAssumed = true;
          ledger.note(
            'offset-assumed',
            'a size with no sign, in the band plan direction',
            page: page,
            example: text,
          );
        } else {
          ledger.note(
            'offset-unsigned',
            'a size with no sign',
            page: page,
            example: text,
          );
        }
      } else if (offset.hz != null) {
        r.inputHz =
            r.outputHz + (offset.hz == 0 ? 0 : offset.sign! * offset.hz!);
      }
    case _Field.tone:
      switch (readTone(text)) {
        case ToneFound(:final tone):
          r.accessTone ??= tone;
        case ToneBlank():
          break;
        case ToneUnclear():
          unparsed('tone');
      }
    case _Field.mode:
      final read = parseModes(text);
      if (read.modes.isNotEmpty) r.modes = {...?r.modes, ...read.modes};
      for (final word in read.unknown) {
        ledger.note('unparsed-value', 'mode', page: page, example: word);
      }
    case _Field.city:
      if (text.length <= 60) {
        r.location = Location(city: text, region: r.location?.region);
      }
    case _Field.region:
      if (RegExp(r'^[A-Za-z]{2}$').hasMatch(text)) {
        r.location = Location(
          city: r.location?.city,
          region: text.toUpperCase(),
        );
      }
    case _Field.status:
      final status = parseStatus(text);
      if (status == null) {
        unparsed('status');
      } else {
        r.status ??= status;
      }
    case _Field.owner:
      if (text.length <= 80) r.owner ??= text;
    case _Field.expiry:
      final coordination = parseExpiry(text, past: pastExpiry);
      if (coordination == null) {
        unparsed('coordination expiry');
      } else {
        r.coordination ??= coordination;
      }
    case _Field.callsign ||
        _Field.output ||
        _Field.attributes ||
        _Field.personal ||
        _Field.none:
      break;
  }
}

/// A tone written as a feature code -- `o t127.3 e`, `o DCS023` -- is the
/// repeater's access tone: `t` followed by a figure, or `DCS` and a code.
/// Takes it from [cell] into [r] and returns what's left, which is then read
/// as flags. A figure that isn't a standard tone, or a code that isn't a
/// DCS code, is noted and not guessed at, and left where it was.
String _takeFeatureTone(RepeaterRow r, String cell, Uri page, Ledger ledger) {
  final pattern = RegExp(
    r'(?<![a-z0-9.])(?:o|c)?(?:t\s?(\d{2,3}\.\d)|dcs\s?(\d{3}))(?![\d.])',
    caseSensitive: false,
  );
  final tone = pattern.firstMatch(cell);
  if (tone == null) return cell;
  final reading = readTone(
    tone.group(1) != null ? tone.group(1)! : 'dcs ${tone.group(2)}',
  );
  if (reading is! ToneFound) {
    ledger.note('unparsed-value', 'tone', page: page, example: tone.group(0));
    return cell;
  }
  r.accessTone ??= reading.tone;
  return cell.replaceRange(tone.start, tone.end, ' ').trim();
}

/// A cell of `input tone: 118.8, output tone: 118.8, RACES`: each `key:
/// value` goes to the field the key names (an input tone is the access
/// tone; an output tone isn't ours), and each bare word is a flag, which is
/// noted and counted, since a flag is structured data we don't model.
void _applyAttributes(RepeaterRow r, String cell, Uri page, Ledger ledger) {
  cell = _takeFeatureTone(r, cell, page, ledger);
  for (final part in cell.split(RegExp(r'[,;]'))) {
    final segment = part.trim();
    if (segment.isEmpty) continue;
    final colon = segment.indexOf(':');
    if (colon < 1) {
      ledger.note('table-flag', segment, page: page);
      continue;
    }
    final key = segment.substring(0, colon).trim();
    final value = segment.substring(colon + 1).trim();
    final field = _classify(key);
    if (field == _Field.none ||
        field == _Field.attributes ||
        field == _Field.personal ||
        field == _Field.callsign ||
        field == _Field.output) {
      ledger.note('table-attribute', key, page: page, example: value);
    } else {
      _apply(
        r,
        field,
        value,
        page,
        ledger,
        pastExpiry: key.toLowerCase().contains('expired'),
      );
    }
  }
}

/// What an expiry cell says. With [past] -- the heading says "expired" --
/// `14.67 yrs` is how long ago it lapsed and a date is when. Without it, a
/// date is when it will or did, and a figure of years is unclear (it could
/// be a term, or the time left) and isn't taken.
Coordination? parseExpiry(String text, {required bool past}) {
  final t = text.trim().toLowerCase();
  final years = RegExp(r'^(\d+(?:\.\d+)?)\s*(?:yrs?|years?)$').firstMatch(t);
  if (years != null) {
    return past
        ? Coordination(
            expired: true,
            yearsExpired: double.parse(years.group(1)!),
          )
        : null;
  }
  DateTime? date;
  final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(t);
  final us = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(t);
  if (iso != null) {
    date = _day(iso.group(1)!, iso.group(2)!, iso.group(3)!);
  } else if (us != null) {
    date = _day(us.group(3)!, us.group(1)!, us.group(2)!);
  }
  if (date == null) return null;
  return past
      ? Coordination(expired: true, expiresOn: date)
      : Coordination(expiresOn: date);
}

DateTime? _day(String year, String month, String day) {
  final y = int.parse(year), m = int.parse(month), d = int.parse(day);
  if (m < 1 || m > 12 || d < 1 || d > 31) return null;
  final date = DateTime.utc(y, m, d);
  return date.month == m ? date : null;
}

/// Gives [r] the standard offset for its band ([standardOffsetHz]), in
/// [sign]'s direction if there is one, and says so in [ledger]; or, where
/// the band has none to assume, says that.
void _assumeOffset(
  RepeaterRow r,
  int? sign,
  String why,
  Uri page,
  Ledger ledger, {
  String? example,
}) {
  final offset = standardOffsetHz(r.outputHz, sign: sign);
  if (offset == null) {
    ledger.note(
      'offset-not-assumed',
      'no standard offset to assume here ($why)',
      page: page,
      example: example,
    );
    return;
  }
  r.inputHz = r.outputHz + offset;
  r.inputAssumed = true;
  ledger.note('offset-assumed', why, page: page, example: example);
}
