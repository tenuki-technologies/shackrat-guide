import 'package:guide_crawler/guide_crawler.dart' show SourcePolicy;
import 'package:guide_data/guide_data.dart';

import 'listing.dart';

/// What a correction rests on: how the person knows.
enum Basis {
  /// They run the repeater: its owner, trustee, or a club officer.
  owner('I run this repeater (owner, trustee or club officer)'),

  /// They've used it.
  onAir('I have used it on the air'),

  /// A web page says so, which they name.
  page('A web page says so');

  const Basis(this.label);

  final String label;
}

/// A correction someone has asked for: the facts they gave, and nothing
/// about them. Only what they filled in is here; a field left blank is
/// "no change", never "none".
class Correction {
  Correction({
    required this.callsign,
    required this.outputHz,
    this.grid,
    this.inputHz,
    this.accessTone,
    this.modes,
    this.city,
    this.region,
    this.country,
    this.status,
    this.owner,
    required this.basis,
    this.page,
    this.note,
  });

  /// The repeater: its callsign (null only for one we have no callsign
  /// for, filed under [grid]) and its output.
  final String? callsign;
  final int outputHz;
  final String? grid;

  final int? inputHz;
  final Tone? accessTone;
  final Set<RepeaterMode>? modes;
  final String? city;
  final String? region;
  final String? country;
  final RepeaterStatus? status;
  final String? owner;

  final Basis basis;

  /// The page it rests on, for [Basis.page]: for the reviewer, never
  /// published as evidence (the crawler reads pages, people don't for it).
  final Uri? page;

  /// What they wrote for the reviewer, which goes only in the pull
  /// request's description.
  final String? note;

  /// The facts it states, by the names [Entry]'s summary uses.
  Map<String, String> get stated => {
    if (inputHz != null) 'Input': '${megahertz(inputHz!)} MHz',
    if (accessTone != null) 'Access tone': describeTone(accessTone!),
    if (modes != null) 'Modes': describeModes(modes!),
    'City': ?city,
    'State or region': ?region,
    'Country': ?country,
    if (status != null) 'Status': status!.name,
    'Run by': ?owner,
  };

  /// The [communitySource] facts with this applied over [existing] (that
  /// source's file as it stands, if there is one): each fact given here
  /// replaces what was said before, the rest stay, and [evidence] -- the
  /// pull request -- is added to the pages.
  SourceFacts apply(SourceFacts? existing, Evidence evidence) {
    final was = existing?.location;
    final city = this.city ?? was?.city;
    final region = this.region ?? was?.region;
    final country = this.country ?? was?.country;
    final anyPlace =
        city != null ||
        region != null ||
        country != null ||
        was?.latitude != null;
    return SourceFacts(
      source: communitySource,
      callsign: callsign,
      grid: callsign == null ? grid : null,
      outputHz: outputHz,
      pages: [...?existing?.pages, evidence],
      inputHz: inputHz ?? existing?.inputHz,
      modes: modes ?? existing?.modes,
      accessTone: accessTone ?? existing?.accessTone,
      location: anyPlace
          ? Location(
              city: city,
              region: region,
              country: country,
              latitude: was?.latitude,
              longitude: was?.longitude,
            )
          : null,
      status: status ?? existing?.status,
      owner: owner ?? existing?.owner,
      coordination: existing?.coordination,
    );
  }
}

/// What the form gave: a [Correction], or what was wrong with it, by field.
class FormResult {
  FormResult.ok(Correction this.correction) : errors = const {};
  FormResult.wrong(this.errors) : correction = null;

  final Correction? correction;
  final Map<String, String> errors;
}

/// The longest a text field may be, and the note.
const maxText = 80;
const maxNote = 1000;

/// Reads the correction form's [fields] (each name with the values it was
/// sent with). For a repeater the Guide has, [entry] is it, and the
/// callsign and output come from there (a callsign may be given for one we
/// had none for); without one, they're required. A page that [policy]
/// refuses isn't taken as what it rests on.
FormResult readCorrection(
  Map<String, List<String>> fields, {
  Entry? entry,
  required SourcePolicy policy,
}) {
  final errors = <String, String>{};
  String? text(String name, {int max = maxText}) {
    final value = (fields[name]?.firstOrNull ?? '').trim();
    if (value.isEmpty) return null;
    if (value.length > max) {
      errors[name] = 'At most $max characters.';
      return null;
    }
    if (max == maxText && value.contains(RegExp(r'[\r\n]'))) {
      errors[name] = 'One line, please.';
      return null;
    }
    return value;
  }

  T? parsed<T>(String name, T Function(String) parse) {
    final value = text(name);
    if (value == null) return null;
    try {
      return parse(value);
    } on FormatException catch (e) {
      errors[name] = e.message;
      return null;
    }
  }

  // The repeater.
  String? callsign = entry?.callsign;
  int? outputHz = entry?.outputHz;
  if (callsign == null) {
    callsign = parsed('callsign', parseCallsign);
    if (entry == null && callsign == null && errors['callsign'] == null) {
      errors['callsign'] = 'The repeater\'s callsign, please.';
    }
  }
  if (outputHz == null) {
    outputHz = parsed('output', parseMegahertz);
    if (outputHz == null && errors['output'] == null) {
      errors['output'] = 'What it transmits on, please.';
    }
  }

  // The facts.
  final input = parsed('input', (v) => parseInput(v, outputHz: outputHz ?? 0));
  final tone = parsed('tone', parseTone);
  final modeNames = fields['mode'] ?? const [];
  Set<RepeaterMode>? modes;
  if (modeNames.isNotEmpty) {
    try {
      modes = {
        for (final m in modeNames) _named(RepeaterMode.values, m, 'mode'),
      };
    } on FormatException catch (e) {
      errors['mode'] = e.message;
    }
  }
  final city = text('city');
  final region = text('region');
  final country = parsed('country', (v) {
    if (!RegExp(r'^[A-Za-z]{2}$').hasMatch(v)) {
      throw const FormatException('Two letters: US, CA, MX.');
    }
    return v.toUpperCase();
  });
  final status = parsed(
    'status',
    (v) => _named(RepeaterStatus.values, v, 'status'),
  );
  final owner = text('owner');

  // What it rests on.
  final basisName = text('basis');
  final basis = Basis.values.where((b) => b.name == basisName).firstOrNull;
  if (basis == null) errors['basis'] = 'How do you know? Choose one.';
  Uri? page;
  final pageText = text('page', max: 500);
  if (basis == Basis.page) {
    final url = pageText == null ? null : Uri.tryParse(pageText);
    if (url == null || !url.hasAuthority) {
      errors['page'] = 'The page\'s address, please: https://...';
    } else if (policy.refusal(url) case final why?) {
      errors['page'] =
          'We can\'t take facts from that page ($why). If you run the '
          'repeater or have used it, say so instead.';
    } else {
      page = url;
    }
  }
  final note = text('note', max: maxNote);
  if (fields['agree']?.firstOrNull != 'yes') {
    errors['agree'] = 'Please confirm, or we can\'t take it.';
  }

  final anything = [
    input,
    tone,
    modes,
    city,
    region,
    country,
    status,
    owner,
  ].any((v) => v != null);
  final named = entry != null && entry.callsign == null && callsign != null;
  if (errors.isEmpty && !anything && !(named || entry == null)) {
    errors['form'] = 'Fill in at least one thing that\'s wrong or missing.';
  }
  if (errors.isNotEmpty) return FormResult.wrong(errors);
  return FormResult.ok(
    Correction(
      callsign: callsign,
      outputHz: outputHz!,
      grid: entry?.grid,
      inputHz: input,
      accessTone: tone,
      modes: modes,
      city: city,
      region: region,
      country: country,
      status: status,
      owner: owner,
      basis: basis!,
      page: page,
      note: note,
    ),
  );
}

/// [text] as a callsign: letters and digits, with a digit in it.
String parseCallsign(String text) {
  final call = text.trim().toUpperCase();
  if (!RegExp(
    r'^[A-Z0-9]{1,3}\d[A-Z0-9]{0,5}(/[A-Z0-9]{1,4})?$',
  ).hasMatch(call)) {
    throw const FormatException('That isn\'t a callsign: W0TST, KD0ABC.');
  }
  return call;
}

/// [text] in megahertz (`146.94`, `146.940`, `927.1375`) as hertz, with no
/// floating point. Amateur bands only: 28 to 1300 MHz.
int parseMegahertz(String text) {
  final match = RegExp(
    r'^(\d{2,4})(?:\.(\d{1,6}))?\s*(?:mhz)?$',
    caseSensitive: false,
  ).firstMatch(text.trim());
  if (match == null) {
    throw const FormatException('In megahertz, please: 146.940.');
  }
  final hertz =
      int.parse(match[1]!) * 1000000 +
      int.parse((match[2] ?? '').padRight(6, '0'));
  if (hertz < 28000000 || hertz > 1300000000) {
    throw const FormatException('Repeaters here are 28 to 1300 MHz.');
  }
  return hertz;
}

/// The input, as a frequency (`146.340`) or an offset from [outputHz]
/// (`-0.6`, `+5`, in megahertz).
int parseInput(String text, {required int outputHz}) {
  final t = text.trim();
  if (t.startsWith('+') || t.startsWith('-')) {
    final match = RegExp(r'^([+-])(\d{1,2})(?:\.(\d{1,6}))?$').firstMatch(t);
    if (match == null || outputHz == 0) {
      throw const FormatException('An offset in megahertz: -0.6, +5.');
    }
    final hz =
        int.parse(match[2]!) * 1000000 +
        int.parse((match[3] ?? '').padRight(6, '0'));
    return parseMegahertz(megahertz(outputHz + (match[1] == '-' ? -hz : hz)));
  }
  return parseMegahertz(t);
}

/// A tone as people write them: `none`, `100.0` (or `100.0 Hz`, `PL 100`),
/// `D023` (or `023 DCS`, `DCS 23`).
Tone parseTone(String text) {
  final t = text.trim().toLowerCase();
  if (const {'none', 'open', 'no tone', 'carrier', 'csq'}.contains(t)) {
    return const NoTone();
  }
  final dcs = RegExp(r'^(?:dcs\s*)?d?(\d{2,3})[ni]?(?:\s*dcs)?$').firstMatch(t);
  if (dcs != null && (t.contains('d'))) {
    final code = int.parse(dcs[1]!);
    if (RegExp(r'[89]').hasMatch('$code')) {
      throw const FormatException('A DCS code is in octal: D023, D754.');
    }
    return Dcs(code);
  }
  final ctcss = RegExp(
    r'^(?:pl|ctcss|tone)?\s*(\d{2,3}(?:\.\d)?)\s*(?:hz)?$',
  ).firstMatch(t);
  if (ctcss != null) {
    final hz = double.parse(ctcss[1]!);
    if (hz >= 60 && hz <= 260) return Ctcss(hz);
  }
  throw const FormatException(
    'A CTCSS tone in hertz (100.0), a DCS code (D023), or "none".',
  );
}

/// A tone as the site shows it.
String describeTone(Tone tone) => switch (tone) {
  NoTone() => 'none (open)',
  Ctcss(:final hz) => '${hz.toStringAsFixed(1)} Hz',
  Dcs(:final code) => 'DCS ${code.toString().padLeft(3, '0')}',
};

/// Modes as the site shows them.
String describeModes(Set<RepeaterMode> modes) =>
    (modes.map(modeName).toList()..sort()).join(', ');

String modeName(RepeaterMode mode) => switch (mode) {
  RepeaterMode.fm => 'FM',
  RepeaterMode.dmr => 'DMR',
  RepeaterMode.dstar => 'D-STAR',
  RepeaterMode.fusion => 'System Fusion',
  RepeaterMode.p25 => 'P25',
  RepeaterMode.nxdn => 'NXDN',
  RepeaterMode.other => 'other',
};

/// The value of [values] named [name]; [FormatException] if none is.
T _named<T extends Enum>(List<T> values, String name, String what) {
  for (final value in values) {
    if (value.name == name) return value;
  }
  throw FormatException('There\'s no $what "$name".');
}
