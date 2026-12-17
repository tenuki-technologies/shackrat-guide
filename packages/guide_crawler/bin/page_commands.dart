import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:crypto/crypto.dart';
import 'package:guide_crawler/guide_crawler.dart';
import 'package:guide_data/facts_tree.dart';

import 'placing.dart';

/// `scan-pages INDEX --pattern REGEX` (or `--urls FILE` for a sitemap): for a
/// source that lists its repeaters a state or a country to a page. Reads
/// INDEX, takes the links on it whose
/// address matches REGEX (and INDEX itself, if it does too), and reads each
/// as a listing of repeaters, writing their facts to `--data/facts`, the
/// source being the site's host. At the fetcher's pace, with robots.txt and
/// the block list as for any page.
class ScanPagesCommand extends Command<int> {
  ScanPagesCommand(this.readFile) {
    argParser
      ..addOption(
        'pattern',
        help: 'A regular expression: which links on the index are listings.',
        mandatory: true,
      )
      ..addOption(
        'urls',
        help:
            'A file of addresses, one a line (a sitemap.txt), '
            'instead of an index page.',
      )
      ..addOption(
        'max',
        help: 'The most listing pages to read.',
        defaultsTo: '200',
      )
      ..addOption(
        'delay',
        help: 'Seconds between requests to one site (a site may ask for more).',
        defaultsTo: '2',
      );
  }

  final String Function(Command<int> command, String option) readFile;

  @override
  String get name => 'scan-pages';

  @override
  String get description =>
      'Read the pages linked from an index as listings of repeaters.';

  @override
  String get invocation => '${runner!.executableName} scan-pages <index-url>';

  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    final urlsFile = argResults!['urls'] as String?;
    if (urlsFile == null && rest.length != 1) {
      usageException('Give the index address, or --urls.');
    }
    final index = rest.isEmpty ? null : Uri.tryParse(rest.single);
    if (urlsFile == null &&
        (index == null || !index.hasScheme || index.host.isEmpty)) {
      usageException('"${rest.single}" is not a web address.');
    }
    final RegExp pattern;
    try {
      pattern = RegExp(argResults!['pattern'] as String);
    } on FormatException catch (e) {
      usageException('--pattern: ${e.message}');
    }
    final max = int.tryParse(argResults!['max'] as String);
    final delay = int.tryParse(argResults!['delay'] as String);
    if (max == null || max < 1 || delay == null || delay < 0) {
      usageException('--max and --delay are numbers.');
    }

    final policy = SourcePolicy.parse(readFile(this, 'blocked'));
    final fetcher = Fetcher(
      policy: policy,
      minDelay: Duration(seconds: delay),
    );
    try {
      final List<Uri> pages;
      if (urlsFile != null) {
        pages = [
          for (final line in File(urlsFile).readAsLinesSync())
            if (Uri.tryParse(line.trim()) case final u?
                when u.hasScheme && pattern.hasMatch(u.toString()))
              u,
        ];
      } else {
        final first = await fetcher.get(index!);
        if (first is! Fetched) {
          stderr.writeln('The index could not be read: $first');
          return 1;
        }
        final page = ParsedPage(first.body, first.url);
        pages = [
          if (pattern.hasMatch(first.url.toString())) first.url,
          for (final link in page.links)
            if (pattern.hasMatch(link.url.toString()) &&
                siteOf(link.url) == siteOf(first.url))
              link.url,
        ];
      }
      final unique = {
        for (final p in pages) p.toString(): p,
      }.values.take(max).toList();
      stdout.writeln(
        '${unique.length} listing pages from ${urlsFile ?? index}',
      );

      final data = Directory(globalResults!['data'] as String)
        ..createSync(recursive: true);
      final ledger = Ledger();
      final report = ScanReport();
      final tree = FactsTree(Directory('${data.path}/facts'));
      final placer = placerFor(this, data, tree);
      final scanner = Scanner(
        fetcher: fetcher,
        tree: tree,
        ledger: ledger,
        placer: placer,
        log: stdout.writeln,
        onCheckpoint: () => File(
          '${data.path}/uncaptured.yaml',
        ).writeAsStringSync(ledger.toYaml()),
      );
      await scanner.readPages(unique, into: report);
      stdout.writeln(
        '\n${report.pagesRead} pages read, ${fetcher.requests} requests, '
        '${report.skipped.values.fold(0, (a, b) => a + b)} not read'
        '${report.skipped.isEmpty ? '' : ' ${report.skipped}'}; '
        '${report.repeaterCount} repeaters; ${report.withInput} with an '
        'input (assumed or said), ${report.withTone} with a tone, '
        '${report.withBoth} with both; with no callsign, '
        '${report.inferred} matched to a callsign, ${report.unidentified} '
        'filed by square, ${report.unplaced} nowhere to put',
      );
      revisitAndSay(placer, tree);
      return 0;
    } finally {
      fetcher.close();
    }
  }
}

/// `ingest-table FILE`: reads a table somebody gave us -- copied from a
/// web page and pasted into a file, or a CSV -- as repeaters, and writes
/// their facts to `--data/facts`, credited to a page. Only for a page the
/// crawler may fetch but can't read (a table a script builds from the site's
/// own data): the page is fetched first, as a scan would, and refused if the
/// crawler couldn't have had it ([ingestRefusal], #715). Never a way round
/// the block list, robots.txt or a bot challenge. `-` reads the standard
/// input.
class IngestTableCommand extends Command<int> {
  IngestTableCommand(this.readFile) {
    argParser
      ..addOption(
        'source',
        help: 'Who it is from, as a host name: council.example.org.',
        mandatory: true,
      )
      ..addOption(
        'page',
        help:
            'The address the table was read at, which the facts cite. '
            'Fetched first: refused if the crawler could not have had it, '
            'or if it frames another site.',
        mandatory: true,
      )
      ..addOption(
        'region',
        help:
            'The state the whole table is in (Texas, or TX), where its rows '
            "don't say: for placing a repeater it gives no callsign for.",
      )
      ..addOption(
        'headers',
        help:
            'The columns, in order, by words a heading would use: '
            '"Callsign,Mode,Output,Input,PL,Coordination,City,Area". '
            'Omitted: the first row is the headings.',
      )
      ..addOption(
        'delimiter',
        help: 'tab (what copying a table pastes as), comma, or a character.',
        defaultsTo: 'tab',
      );
  }

  /// Reads a file a global option names: the block list, here.
  final String Function(Command<int> command, String option) readFile;

  @override
  String get name => 'ingest-table';

  @override
  String get description =>
      'Read a pasted table (a file, or - for the input) as repeaters.';

  @override
  String get invocation => '${runner!.executableName} ingest-table <file>';

  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    if (rest.length != 1) usageException('Give the file, or -.');
    final page = Uri.tryParse(argResults!['page'] as String);
    if (page == null || !page.hasScheme || page.host.isEmpty) {
      usageException('--page is not a web address.');
    }
    final delimiter = switch (argResults!['delimiter'] as String) {
      'tab' => '\t',
      'comma' => ',',
      final other when other.length == 1 => other,
      _ => usageException('--delimiter is tab, comma or one character.'),
    };
    final text = rest.single == '-'
        ? await stdin.transform(const SystemEncoding().decoder).join()
        : File(rest.single).readAsStringSync();
    // What was given to us, kept as it came (in `--data/pasted/`, not
    // published) and hashed, so the facts made from it can be tied to it.
    final digest = sha256.convert(utf8.encode(text)).toString();
    var lines = parseDelimited(text, delimiter: delimiter);
    final List<String> headers;
    final given = argResults!['headers'] as String?;
    if (given == null) {
      if (lines.isEmpty) usageException('The table is empty.');
      headers = lines.first;
      lines = lines.sublist(1);
    } else {
      headers = [for (final h in given.split(',')) h.trim()];
    }
    final String source = argResults!['source'] as String;
    try {
      normalizeSourceName(source);
    } on FormatException catch (e) {
      usageException('--source: ${e.message}');
    }

    // Nothing is kept or written until the page is known to be one the
    // crawler itself could have fetched (#715).
    final fetcher = Fetcher(
      policy: SourcePolicy.parse(readFile(this, 'blocked')),
    );
    final String? refusal;
    try {
      refusal = await ingestRefusal(fetcher, page: page, source: source);
    } finally {
      fetcher.close();
    }
    if (refusal != null) {
      stderr.writeln('Not taken: $refusal.');
      return 1;
    }

    final data = Directory(globalResults!['data'] as String)
      ..createSync(recursive: true);
    final on = DateTime.now().toUtc();
    final keep = File(
      '${data.path}/pasted/${normalizeSourceName(source)}/'
      '${on.toIso8601String().replaceAll(':', '')}-${digest.substring(0, 12)}.txt',
    )..parent.createSync(recursive: true);
    keep.writeAsStringSync(text);
    final ledger = Ledger();
    final tree = FactsTree(Directory('${data.path}/facts'));
    final region = argResults!['region'] as String?;
    if (region != null && usStateCode(region) == null) {
      usageException('--region: "$region" is not a US state.');
    }
    final placer = placerFor(this, data, tree, regions: {source: ?region});
    final report = ingestTable(
      lines,
      headers: headers,
      source: source,
      page: page,
      on: on,
      tree: tree,
      ledger: ledger,
      sha256: digest,
      placer: placer,
    );
    File('${data.path}/uncaptured.yaml').writeAsStringSync(ledger.toYaml());
    stdout.writeln(
      '${report.rowLines} rows (${report.otherLines} other lines left out); '
      '${report.rowsSkipped} not repeaters; ${report.repeaters} repeaters '
      'for $source: ${report.withInput} with an input (said or assumed), '
      '${report.withTone} with a tone'
      '${report.unwritable == 0 ? '' : ', ${report.unwritable} unwritable'}',
    );
    stdout.writeln(
      'with no callsign: ${report.inferred} matched to a callsign, '
      '${report.unidentified} filed by square, ${report.unplaced} nowhere '
      'to put',
    );
    revisitAndSay(placer, tree);
    stdout.writeln(
      'marked as copied by a person; the text kept at ${keep.path}, '
      'sha256 $digest',
    );
    return 0;
  }
}
