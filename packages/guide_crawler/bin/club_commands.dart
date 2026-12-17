import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:guide_crawler/guide_crawler.dart';

/// The folder `l_amat.zip` was unpacked into, checked: it needs `EN.dat`
/// and `HD.dat`.
Directory fccDirectory(Command<int> command, String? path) {
  if (path == null) {
    command.usageException('Give --fcc, the unpacked l_amat folder.');
  }
  final directory = Directory(path);
  for (final file in ['EN.dat', 'HD.dat']) {
    if (!File('${directory.path}/$file').existsSync()) {
      command.usageException('No $file in $path.');
    }
  }
  return directory;
}

/// `guess-clubs --fcc DIR`: for each FCC club not yet on the clubs file,
/// guesses where its website might be (its callsign, the initials of its
/// name, its name run together, under the common top-level domains), asks
/// the DNS which exist, reads those, and keeps a guess only if the page shows
/// it's the club's. Adds to the clubs file (`--clubs`) as it goes, and
/// remembers which clubs it has tried (`--data/guess_tried.txt`) so a run
/// stopped halfway goes on from there.
class GuessClubsCommand extends Command<int> {
  GuessClubsCommand(this.readFile) {
    argParser
      ..addOption('fcc', help: 'The folder l_amat.zip was unpacked into.')
      ..addOption('limit', help: 'The most clubs to try this time.')
      ..addOption(
        'only',
        help: 'Comma-separated callsigns: try just these, tried before or not.',
      )
      ..addOption(
        'workers',
        help: 'How many clubs are tried at once (each host is still paced).',
        defaultsTo: '8',
      )
      ..addOption(
        'delay',
        help: 'Seconds between requests to one site.',
        defaultsTo: '2',
      );
  }

  /// Reads a file named by one of the global options.
  final String Function(Command<int> command, String option) readFile;

  @override
  String get name => 'guess-clubs';

  @override
  String get description =>
      "Guess clubs' websites from their callsigns and names, and check each.";

  @override
  Future<int> run() async {
    final directory = fccDirectory(this, argResults!['fcc'] as String?);
    final workers = int.tryParse(argResults!['workers'] as String);
    final delay = int.tryParse(argResults!['delay'] as String);
    final limitText = argResults!['limit'] as String?;
    final limit = limitText == null ? null : int.tryParse(limitText);
    if (workers == null || workers < 1 || delay == null || delay < 0) {
      usageException('--workers and --delay are numbers.');
    }
    if (limitText != null && limit == null) {
      usageException('--limit is a number.');
    }

    final data = Directory(globalResults!['data'] as String)
      ..createSync(recursive: true);
    final store = ClubTree(Directory(globalResults!['clubs'] as String));
    final tried = CallsignLog(File('${data.path}/guess_tried.txt'));
    final fccClubs = readFccClubs(directory);
    stdout.writeln(
      '${fccClubs.length} active organisations in the FCC file, '
      '${store.keys.length} websites kept, ${tried.seen.length} clubs tried',
    );

    final policy = SourcePolicy.parse(readFile(this, 'blocked'));
    final pacer = HostPacer();
    final fetchers = [
      for (var i = 0; i < workers; i++)
        Fetcher(
          policy: policy,
          minDelay: Duration(seconds: delay),
          pacer: pacer,
        ),
    ];
    try {
      final guesser = ClubGuesser(fetchers: fetchers, log: stdout.writeln);
      final only = argResults!['only'] as String?;
      final chosen = only == null
          ? null
          : {
              for (final c in only.split(','))
                if (c.trim().isNotEmpty) c.trim().toUpperCase(),
            };
      final found = await guesser.run(
        chosen == null
            ? fccClubs.values
            : [
                for (final c in chosen)
                  if (fccClubs[c] != null) fccClubs[c]!,
              ],
        on: DateTime.now(),
        skip: chosen == null ? tried.seen : const {},
        limit: limit,
        onFound: store.add,
        onTried: tried.add,
      );
      stdout.writeln(
        '\n${guesser.tried} clubs tried, ${found.length} found, '
        '${guesser.lookups} name lookups; ${store.keys.length} websites in '
        '${store.root.path}',
      );
      return 0;
    } finally {
      for (final f in fetchers) {
        f.close();
      }
    }
  }
}

/// `club-links --fcc DIR [--hub URL]...`: reads pages that list clubs -- the
/// `--hub` addresses and those in `sources/club_hubs.txt` -- and, with
/// `--from-clubs`, the links pages of the clubs already found, and keeps
/// each club they link to that the FCC lists and whose own page shows it's
/// the club's. Adds to the clubs file as it goes; run again, the clubs it
/// found give it more pages to read.
class ClubLinksCommand extends Command<int> {
  ClubLinksCommand(this.readFile) {
    argParser
      ..addOption('fcc', help: 'The folder l_amat.zip was unpacked into.')
      ..addMultiOption('hub', help: 'A page that lists clubs (repeatable).')
      ..addOption(
        'hubs-file',
        help: 'A file of such pages, one a line (# for comments).',
        defaultsTo: '../../sources/club_hubs.txt',
      )
      ..addFlag(
        'from-clubs',
        help: 'Also read the home and links pages of the clubs already found.',
      )
      ..addOption(
        'delay',
        help: 'Seconds between requests to one site.',
        defaultsTo: '2',
      );
  }

  final String Function(Command<int> command, String option) readFile;

  @override
  String get name => 'club-links';

  @override
  String get description =>
      'Find clubs from the links on pages that list clubs.';

  @override
  Future<int> run() async {
    final directory = fccDirectory(this, argResults!['fcc'] as String?);
    final delay = int.tryParse(argResults!['delay'] as String);
    if (delay == null || delay < 0) usageException('--delay is a number.');

    final hubs = <Uri>[
      for (final text in argResults!['hub'] as List<String>)
        if (Uri.tryParse(text) case final u? when u.hasScheme) u,
    ];
    final hubsFile = File(argResults!['hubs-file'] as String);
    if (hubsFile.existsSync()) {
      for (final line in hubsFile.readAsLinesSync()) {
        final text = line.split('#').first.trim();
        if (text.isEmpty) continue;
        final url = Uri.tryParse(text);
        if (url != null && url.hasScheme && url.host.isNotEmpty) hubs.add(url);
      }
    }

    final store = ClubTree(Directory(globalResults!['clubs'] as String));
    final fccClubs = readFccClubs(directory);
    final policy = SourcePolicy.parse(readFile(this, 'blocked'));
    final fetcher = Fetcher(
      policy: policy,
      minDelay: Duration(seconds: delay),
    );
    try {
      final follower = ClubLinkFollower(
        fetcher: fetcher,
        fccClubs: fccClubs,
        log: stdout.writeln,
      );
      if (argResults!['from-clubs'] as bool) {
        for (final club in store.readAll()) {
          hubs.addAll(await follower.hubsOf(club));
        }
      }
      stdout.writeln(
        '${fccClubs.length} active organisations in the FCC file, '
        '${store.keys.length} websites kept, ${hubs.length} pages to read',
      );
      final found = await follower.run(
        hubs: hubs.toSet(),
        on: DateTime.now(),
        known: store.keys,
        onFound: store.add,
      );
      stdout.writeln(
        '\n${found.length} new clubs found; ${store.keys.length} websites in '
        '${store.root.path}',
      );
      return 0;
    } finally {
      fetcher.close();
    }
  }
}
