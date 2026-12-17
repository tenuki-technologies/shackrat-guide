import 'fields.dart';

/// Where a repeater stands with its frequency coordinator, as a source says
/// it: its coordination has expired, for how long, or runs out on a date.
///
/// What a source states and nothing more. "Expired 14.67 yrs" is [expired]
/// and [yearsExpired] 14.67, as of when the page was read (the evidence's
/// date says when); it isn't turned into a date here, since a figure of
/// years has no more precision than it was given. A repeater whose
/// coordination has lapsed may still be on the air, so this isn't a
/// status: it's its own fact.
class Coordination {
  const Coordination({this.expired, this.yearsExpired, this.expiresOn});

  /// Whether the coordination has lapsed, if the source says.
  final bool? expired;

  /// How long ago, in years, as the source gives it.
  final double? yearsExpired;

  /// The date it lapses, or lapsed, if the source gives one (UTC, a day).
  final DateTime? expiresOn;

  bool get isEmpty =>
      expired == null && yearsExpired == null && expiresOn == null;

  Map<String, dynamic> toJson() => {
    'expired': ?expired,
    'yearsExpired': ?yearsExpired,
    'expiresOn': ?expiresOn?.toUtc().toIso8601String().substring(0, 10),
  };

  factory Coordination.fromJson(Map<String, dynamic> json) {
    final expired = json['expired'];
    if (expired != null && expired is! bool) {
      throw FormatException('"expired" is not true or false', json);
    }
    final years = optionalDouble(json, 'yearsExpired');
    if (years != null && years < 0) {
      throw FormatException('"yearsExpired" is negative', json);
    }
    final on = optionalString(json, 'expiresOn');
    final date = on == null ? null : DateTime.tryParse(on);
    if (on != null && date == null) {
      throw FormatException('"expiresOn" is not a date', json);
    }
    final coordination = Coordination(
      expired: expired as bool?,
      yearsExpired: years,
      expiresOn: date == null
          ? null
          : DateTime.utc(date.year, date.month, date.day),
    );
    if (coordination.isEmpty) {
      throw FormatException('"coordination" says nothing', json);
    }
    return coordination;
  }
}
