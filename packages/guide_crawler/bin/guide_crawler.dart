import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:guide_crawler/guide_crawler.dart';
import 'package:guide_data/facts_tree.dart';

import 'club_commands.dart';
import 'page_commands.dart';
import 'placing.dart';

Future<void> main(List<String> arguments) async {
  // Where they are from this package, which is where `dart run` is.
  final runner =
      CommandRunner<int>(
          'guide_crawler',
          "ShackRat Guide's crawler: never reads where it's blocked, and "
              'starts from the clubs it was given.',
        )
        ..argParser.addOption(
          'blocked',
          help: 'The hosts it never reads.',
          defaultsTo: '../../sources/blocked.yaml',
        )
        ..argParser.addOption(
          'clubs',
          help: 'The folder of clubs it starts from, a file for each website.',
          defaultsTo: '../../sources/clubs',
        )
        ..argParser.addOption(
          'data',
          help:
              'Where a scan writes: facts/, coordinators.yaml, uncaptured.yaml.',
          defaultsTo: '../../data',
        )
        ..argParser.addOption(
          'gazetteer',
          help:
              "The Census Bureau's Gazetteer files, unpacked: where a "
              'repeater with no callsign is placed by its city.',
          defaultsTo: '../../tmp/gazetteer',
        )
        ..addCommand(_CheckCommand())
        ..addCommand(_ClubsCommand())
        ..addCommand(_ScanCommand())
        ..addCommand(_FindClubsCommand())
        ..addCommand(GuessClubsCommand(_read))
        ..addCommand(ClubLinksCommand(_read))
        ..addCommand(ScanPagesCommand(_read))
        ..addCommand(IngestTableCommand(_read))
        ..addCommand(PlaceUnidentifiedCommand());
  try {
    exitCode = await runner.run(arguments) ?? 0;
  } on UsageException catch (e) {
    stderr.writeln(e);
    exitCode = 64;
  } on FormatException catch (e) {
    stderr.writeln(e.message);
    exitCode = 65;
  }
}

/// The text of the file named by the global option [name].
String _read(Command<int> command, String name) {
  final file = File(command.globalResults![name] as String);
  if (!file.existsSync()) {
    command.usageException('No such file: ${file.path}.');
  }
  return file.readAsStringSync();
}

/// `check URL...`: says whether each may be read, and why not if not.
/// Reads nothing itself.
class _CheckCommand extends Command<int> {
  @override
  String get name => 'check';

  @override
  String get description => 'Say whether each address may be read.';

  @override
  String get invocation => '${runner!.executableName} check <url>...';

  @override
  int run() {
    final urls = argResults!.rest;
    if (urls.isEmpty) usageException('Give at least one address.');
    final policy = SourcePolicy.parse(_read(this, 'blocked'));
    var refused = 0;
    for (final text in urls) {
      final url = Uri.tryParse(text);
      final why = url == null ? 'not an address' : policy.refusal(url);
      if (why == null) {
        stdout.writeln('may read  $text');
      } else {
        refused++;
        stdout.writeln('may not   $text  ($why)');
      }
    }
    return refused == 0 ? 0 : 1;
  }
}

/// `clubs`: checks the clubs file, and says which clubs' websites are on
/// the blocked list. Reads nothing from the web.
class _ClubsCommand extends Command<int> {
  @override
  String get name => 'clubs';

  @override
  String get description =>
      "Check the clubs file, and say which clubs' websites are blocked.";

  @override
  int run() {
    final policy = SourcePolicy.parse(_read(this, 'blocked'));
    final clubs = ClubTree(
      Directory(globalResults!['clubs'] as String),
    ).readAll();
    final calls = {for (final c in clubs) c.callsign}.length;
    var blocked = 0;
    for (final club in clubs) {
      final why = policy.refusal(club.website);
      if (why != null) {
        blocked++;
        stdout.writeln('${club.callsign}  ${club.name}: $why');
      }
    }
    stdout.writeln(
      '${clubs.length} websites of $calls clubs, $blocked blocked'
      '${blocked == 0 ? '' : ' (to be removed)'}.',
    );
    return blocked == 0 ? 0 : 1;
  }
}

/// `scan SEED`: starts from a page of links to coordinators, visits some of
/// the sites it finds, and writes what it can read. It obeys every site's
/// robots.txt and the block list, and goes at the fetcher's pace.
class _ScanCommand extends Command<int> {
  _ScanCommand() {
    argParser
      ..addOption(
        'max-coordinators',
        help: 'How many of the sites the seed links to to visit.',
        defaultsTo: '5',
      )
      ..addOption(
        'max-pages',
        help: 'How many pages of each site to read.',
        defaultsTo: '5',
      )
      ..addOption(
        'delay',
        help: 'Seconds between requests to one site (a site may ask for more).',
        defaultsTo: '2',
      )
      ..addOption(
        'only',
        help:
            'Comma-separated sites, as coordinators.yaml names them: visit '
            'just these.',
      )
      ..addFlag(
        'render',
        help:
            'Read a page that needs its scripts run through a headless '
            'browser (Chrome, Chromium or Edge), under the same rules as '
            "any request: block list, robots.txt, the site's own address "
            'only, the same pace.',
      )
      ..addOption(
        'browser',
        help:
            'The browser to use with --render. Default: CHROME_PATH, or '
            'one found in the usual places.',
      )
      ..addOption(
        'skip-fresh',
        help:
            'Hours: skip a site whose facts in --data were read within this '
            'long. To resume an interrupted scan, run it again with this.',
      );
  }

  @override
  String get name => 'scan';

  @override
  String get description =>
      'Scan from a page of coordinator links, and write what it reads.';

  @override
  String get invocation => '${runner!.executableName} scan <seed-url>';

  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    if (rest.length != 1) usageException('Give the seed address.');
    final seed = Uri.tryParse(rest.single);
    if (seed == null || !seed.hasScheme || seed.host.isEmpty) {
      usageException('"${rest.single}" is not a web address.');
    }
    int number(String name, {int min = 0}) {
      final value = int.tryParse(argResults![name] as String);
      if (value == null || value < min) {
        usageException('--$name must be a number from $min.');
      }
      return value;
    }

    final policy = SourcePolicy.parse(_read(this, 'blocked'));
    final fetcher = Fetcher(
      policy: policy,
      minDelay: Duration(seconds: number('delay')),
    );
    Renderer? renderer;
    if (argResults!['render'] as bool) {
      final path =
          (argResults!['browser'] as String?) ?? Renderer.findBrowser();
      if (path == null || !File(path).existsSync()) {
        usageException(
          'No browser found for --render: install Chrome or Chromium, or '
          'name one with --browser or CHROME_PATH.',
        );
      }
      renderer = Renderer(fetcher: fetcher, executablePath: path);
    }
    final data = Directory(globalResults!['data'] as String);
    stdout.writeln('Scanning from $seed, writing to ${data.path}');
    final tree = FactsTree(Directory('${data.path}/facts'));
    final placer = placerFor(this, data, tree);
    try {
      final report = await scanTo(
        data,
        fetcher: fetcher,
        renderer: renderer,
        placer: placer,
        options: ScanOptions(
          seed: seed,
          maxCoordinators: number('max-coordinators'),
          maxPagesPerSite: number('max-pages', min: 1),
          only: argResults!['only'] == null
              ? null
              : {
                  for (final s in (argResults!['only'] as String).split(','))
                    if (s.trim().isNotEmpty) s.trim().toLowerCase(),
                },
          skipFreshWithin: argResults!['skip-fresh'] == null
              ? null
              : Duration(minutes: (number('skip-fresh') * 60)),
        ),
        log: stdout.writeln,
      );
      stdout
        ..writeln('')
        ..writeln(
          '${report.pagesRead} pages read'
          '${report.rendered == 0 ? '' : ' (${report.rendered} through the browser)'}, '
          '${fetcher.requests} requests, '
          '${report.skipped.values.fold(0, (a, b) => a + b)} not read '
          '${report.skipped.isEmpty ? '' : report.skipped}',
        )
        ..writeln(
          '${report.coordinators.length} coordinator sites found, '
          '${report.visited.length} visited'
          '${report.fresh.isEmpty ? '' : ', ${report.fresh.length} skipped as recently read'}',
        )
        ..writeln(
          '${report.tablesSeen} tables seen, ${report.tablesRead} read as '
          'repeater lists; ${report.repeaterCount} repeaters from '
          '${report.repeaters.length} sites',
        )
        ..writeln(
          'of those: ${report.withInput} with offset or input, '
          '${report.withTone} with tone, ${report.withBoth} with both; '
          '${report.expired} with an expired coordination',
        )
        ..writeln(
          'given with no callsign: ${report.inferred} matched to a callsign, '
          '${report.unidentified} filed by square, ${report.unplaced} '
          'nowhere to put',
        );
      revisitAndSay(placer, tree);
      for (final site in report.repeaters.keys.toList()..sort()) {
        stdout.writeln(
          '  $site: ${report.repeaters[site]} repeaters, '
          '${report.bothBySite[site] ?? 0} with offset and tone, '
          '${report.expiredBySite[site] ?? 0} expired',
        );
      }
      return 0;
    } finally {
      await renderer?.close();
      fetcher.close();
    }
  }
}

/// `find-clubs --fcc DIR`: joins the websites that coordinators' pages link
/// beside repeaters (`owner_links.yaml`, from `scan`) to the FCC's club
/// licences by callsign, reads each website, and writes the clubs it found
/// to `--data/clubs.yaml`. Runs again from where it left off.
class _FindClubsCommand extends Command<int> {
  _FindClubsCommand() {
    argParser
      ..addOption(
        'fcc',
        help:
            'The folder l_amat.zip was unpacked into (EN.dat and HD.dat). '
            'Only the names, callsigns, cities and states of organisations are '
            'read from it.',
      )
      ..addOption('limit', help: 'The most websites to try this time.')
      ..addOption(
        'delay',
        help: 'Seconds between requests to one site.',
        defaultsTo: '2',
      );
  }

  @override
  String get name => 'find-clubs';

  @override
  String get description =>
      "Find clubs' websites from coordinators' links and the FCC's club licences.";

  @override
  Future<int> run() async {
    final fcc = argResults!['fcc'] as String?;
    if (fcc == null) usageException('Give --fcc, the unpacked l_amat folder.');
    final directory = Directory(fcc);
    for (final file in ['EN.dat', 'HD.dat']) {
      if (!File('${directory.path}/$file').existsSync()) {
        usageException('No $file in $fcc.');
      }
    }
    final data = Directory(globalResults!['data'] as String);
    final linksFile = File('${data.path}/owner_links.yaml');
    if (!linksFile.existsSync()) {
      usageException('No ${linksFile.path}: run a scan first.');
    }
    final delay = int.tryParse(argResults!['delay'] as String);
    if (delay == null || delay < 0) usageException('--delay is a number.');
    final limitText = argResults!['limit'] as String?;
    final limit = limitText == null ? null : int.tryParse(limitText);
    if (limitText != null && limit == null) {
      usageException('--limit is a number.');
    }

    final store = ClubTree(Directory(globalResults!['clubs'] as String));
    final fccClubs = readFccClubs(directory);
    final links = parseOwnerLinks(linksFile.readAsStringSync());
    stdout.writeln(
      '${fccClubs.length} active organisations in the FCC file, '
      '${links.length} owner links, ${store.keys.length} websites already '
      'found',
    );

    final policy = SourcePolicy.parse(_read(this, 'blocked'));
    final fetcher = Fetcher(
      policy: policy,
      minDelay: Duration(seconds: delay),
    );
    try {
      final findings = await ClubFinder(fetcher: fetcher, log: stdout.writeln)
          .find(
            links: links,
            fccClubs: fccClubs,
            on: DateTime.now(),
            known: store.keys,
            limit: limit,
            onFound: store.add,
          );
      final kept = findings.where((f) => f.club != null).length;
      final joined = links
          .where((l) => fccClubs.containsKey(l.callsign))
          .length;
      stdout
        ..writeln('')
        ..writeln(
          '$joined owner links are for an FCC club; $kept new clubs found, '
          '${findings.length - kept} not read; ${store.keys.length} websites '
          'in ${store.root.path}',
        );
      return 0;
    } finally {
      fetcher.close();
    }
  }
}
