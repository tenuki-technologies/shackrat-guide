import 'fields.dart';

/// The tone a repeater wants to hear before it will repeat: none (it's
/// open), a CTCSS tone, or a DCS code.
sealed class Tone {
  const Tone();

  Map<String, dynamic> toJson();

  factory Tone.fromJson(Map<String, dynamic> json) =>
      switch (requiredString(json, 'type')) {
        'none' => const NoTone(),
        'ctcss' => Ctcss(optionalDouble(json, 'hz') ?? _missing(json, 'hz')),
        'dcs' => Dcs(requiredInt(json, 'code')),
        final other => throw FormatException('Unknown tone "$other"', json),
      };

  static Never _missing(Map<String, dynamic> json, String key) =>
      throw FormatException('"$key" is missing', json);
}

/// An open repeater: no tone needed.
class NoTone extends Tone {
  const NoTone();

  @override
  Map<String, dynamic> toJson() => {'type': 'none'};
}

/// A CTCSS (PL) tone, in hertz: 88.5, 100.0, 141.3.
class Ctcss extends Tone {
  const Ctcss(this.hz);

  final double hz;

  @override
  Map<String, dynamic> toJson() => {'type': 'ctcss', 'hz': hz};
}

/// A DCS code, as the digits are usually written: 23, 411.
class Dcs extends Tone {
  const Dcs(this.code);

  final int code;

  @override
  Map<String, dynamic> toJson() => {'type': 'dcs', 'code': code};
}
