import 'dart:convert';

import 'fields.dart';
import 'repeater.dart';

/// The version of the published file's layout. A change that would break
/// a reader's program raises it; adding a field doesn't.
const int schemaVersion = 1;

/// [repeaters] as the published JSON file: sorted by id and indented, so
/// that an unchanged repeater is an unchanged line and the data
/// repository's history shows what changed, not how it was shuffled.
String encodeDirectory(Iterable<Repeater> repeaters) {
  final sorted = repeaters.toList()..sort((a, b) => a.id.compareTo(b.id));
  const encoder = JsonEncoder.withIndent('  ');
  return '${encoder.convert({
    'schema': schemaVersion,
    'repeaters': [for (final r in sorted) r.toJson()],
  })}\n';
}

/// The repeaters in a published JSON file. [FormatException] if it isn't
/// one, or is of a layout this can't read.
List<Repeater> decodeDirectory(String text) {
  final Object? json = jsonDecode(text);
  if (json is! Map<String, dynamic>) {
    throw const FormatException('Not a ShackRat Guide file');
  }
  final schema = json['schema'];
  if (schema != schemaVersion) {
    throw FormatException(
      'Layout version $schema, and this reads $schemaVersion',
    );
  }
  return [
    for (final r in requiredObjects(json, 'repeaters')) Repeater.fromJson(r),
  ];
}
