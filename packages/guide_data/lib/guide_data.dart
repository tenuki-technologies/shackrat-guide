/// ShackRat Guide's repeater data: the model, and the published files.
///
/// Pure Dart, and independent of the rest of ShackRat: the Guide's code is
/// to be GPL, so nothing here may import ShackRat's, and nothing of
/// ShackRat's may import this (guide/README.md).
library;

export 'src/directory_json.dart'
    show decodeDirectory, encodeDirectory, schemaVersion;
export 'src/coordination.dart';
export 'src/evidence.dart';
export 'src/maidenhead.dart';
export 'src/repeater.dart';
export 'src/source_facts.dart' show SourceFacts, normalizeSourceName;
export 'src/tone.dart';
