/// Reading fields out of decoded JSON, saying which one was wrong. The
/// published files are read by strangers' programs as well as ours, and
/// edited by hand now and then: a bad one should be named, not crash
/// somewhere downstream.
library;

/// [json]'s [key] as a string; [FormatException] if it isn't one.
String requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is String && value.isNotEmpty) return value;
  throw FormatException('"$key" is missing, or not a string', json);
}

/// [json]'s [key] as a whole number.
int requiredInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is int) return value;
  throw FormatException('"$key" is missing, or not a whole number', json);
}

/// [json]'s [key] as a number, or null where it's absent.
double? optionalDouble(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is num) return value.toDouble();
  throw FormatException('"$key" is not a number', json);
}

/// [json]'s [key] as a string, or null where it's absent.
String? optionalString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is String) return value;
  throw FormatException('"$key" is not a string', json);
}

/// [json]'s [key] as an object; [FormatException] if it isn't one.
Map<String, dynamic> requiredMap(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is Map<String, dynamic>) return value;
  throw FormatException('"$key" is missing, or not an object', json);
}

/// [json]'s [key] as a list of objects; [FormatException] if it isn't one.
List<Map<String, dynamic>> requiredObjects(
  Map<String, dynamic> json,
  String key,
) {
  final value = json[key];
  if (value is List && value.every((e) => e is Map<String, dynamic>)) {
    return value.cast<Map<String, dynamic>>();
  }
  throw FormatException('"$key" is missing, or not a list of objects', json);
}

/// The value of [values] named [name]; [FormatException] if none is.
T enumNamed<T extends Enum>(List<T> values, String name, String what) {
  for (final value in values) {
    if (value.name == name) return value;
  }
  throw FormatException('Unknown $what "$name"');
}
