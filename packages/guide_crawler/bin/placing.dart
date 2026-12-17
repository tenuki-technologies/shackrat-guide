import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:guide_crawler/guide_crawler.dart';
import 'package:guide_data/facts_tree.dart';
import 'package:yaml/yaml.dart';

/// The placer for a run that writes to [tree] under [data]: with the
/// gazetteer the global `--gazetteer` names (if it's there), the state of
/// each coordinator that serves only one (from `data/coordinators.yaml`,
/// and [regions] besides), and every repeater in [tree] that has a
/// callsign known to it.
Placer placerFor(
  Command<int> command,
  Directory data,
  FactsTree tree, {
  Map<String, String> regions = const {},
}) {
  final directory = Directory(command.globalResults!['gazetteer'] as String);
  Gazetteer? gazetteer;
  if (directory.existsSync()) {
    gazetteer = Gazetteer.load(directory);
    stdout.writeln(
      'gazetteer: ${gazetteer.length} place names from ${directory.path}',
    );
  } else {
    stdout.writeln(
      'no gazetteer at ${directory.path}: a repeater with no callsign is '
      'matched by its city only, and not filed by square',
    );
  }
  final placer = Placer(
    gazetteer: gazetteer,
    sourceRegions: {...coordinatorRegions(data), ...regions},
  );
  tree.readAll().forEach(placer.know);
  return placer;
}

/// From `data/coordinators.yaml`, the state each coordinator serves, where
/// it serves one: a council linked under "Virginia" is a council for
/// Virginia.
Map<String, String> coordinatorRegions(Directory data) {
  final file = File('${data.path}/coordinators.yaml');
  if (!file.existsSync()) return const {};
  final Object? document = loadYaml(file.readAsStringSync());
  if (document is! YamlMap || document['coordinators'] is! YamlList) {
    return const {};
  }
  return {
    for (final c in document['coordinators'] as YamlList)
      if (c is YamlMap &&
          c['site'] is String &&
          c['regions'] is YamlList &&
          (c['regions'] as YamlList).length == 1)
        c['site'] as String: '${(c['regions'] as YamlList).single}',
  };
}

/// Places again every repeater in [tree] with no callsign, and says what
/// came of it.
void revisitAndSay(Placer placer, FactsTree tree) {
  stdout.writeln('placed again: ${placer.revisit(tree)}');
}

/// `place-unidentified`: places again the repeaters filed with no callsign,
/// against everything in the tree: for after another source has been read
/// that may name them, or the gazetteer has been added to.
class PlaceUnidentifiedCommand extends Command<int> {
  @override
  String get name => 'place-unidentified';

  @override
  String get description =>
      'Match the repeaters filed with no callsign to the ones with one.';

  @override
  int run() {
    final data = Directory(globalResults!['data'] as String);
    final tree = FactsTree(Directory('${data.path}/facts'));
    revisitAndSay(placerFor(this, data, tree), tree);
    return 0;
  }
}
