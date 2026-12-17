import 'dart:convert';
import 'dart:io';

import 'package:guide_data/facts_tree.dart';
import 'package:guide_data/guide_data.dart';

import 'club_finder.dart';
import 'discovery.dart';
import 'facts_writing.dart';
import 'fetcher.dart';
import 'ledger.dart';
import 'page.dart';
import 'placement.dart';
import 'render.dart';
import 'repeater_tables.dart';

/// How far a scan goes.
class ScanOptions {
  const ScanOptions({
    required this.seed,
    this.maxCoordinators = 5,
    this.maxPagesPerSite = 5,
    this.skipFreshWithin,
    this.only,
  });

  /// Where it starts: a page of links to the sites that coordinate or list
  /// repeaters.
  final Uri seed;

  /// How many of the sites the seed links to are visited, in the order
  /// they're linked.
  final int maxCoordinators;

  /// How many pages of a site are read, the first being the one the seed
  /// linked to. Each costs a request at the fetcher's pace.
  final int maxPagesPerSite;

  /// A site whose facts in the tree were read within this long isn't visited
  /// again: how an interrupted scan is resumed, by running it again. Null
  /// visits every site.
  final Duration? skipFreshWithin;

  /// If given, only these sites (as the coordinators file names them) are
  /// visited: to read again just the ones a fix to the reader helps, without
  /// reading them all.
  final Set<String>? only;
}

/// What a scan did.
class ScanReport {
  /// Pages read, and pages not, by why not.
  int pagesRead = 0;

  /// Of those, how many were read through the browser.
  int rendered = 0;
  final skipped = <String, int>{};

  /// Sites the seed linked to that look like coordinators, and the ones
  /// visited.
  final coordinators = <Coordinator>[];
  final visited = <String>[];

  /// Sites not visited because their facts were read recently enough.
  final fresh = <String>[];

  int tablesSeen = 0;
  int tablesRead = 0;

  /// Repeaters found, by site.
  final repeaters = <String, int>{};

  int get repeaterCount => repeaters.values.fold(0, (a, b) => a + b);

  /// Of those, how many say where they listen (an input or an offset), say
  /// their access tone (a tone, or that there's none), both, and that their
  /// coordination has lapsed. The first three are what a repeater needs to
  /// be of use, so what's missing is the first thing to look at.
  /// The same, for each site: how many repeaters, and how many have both.
  final bothBySite = <String, int>{};
  final expiredBySite = <String, int>{};

  int withInput = 0;
  int withTone = 0;
  int withBoth = 0;
  int expired = 0;

  /// Of the repeaters given with no callsign: matched to one another source
  /// gave, filed under their square, and put nowhere.
  int inferred = 0;
  int unidentified = 0;
  int unplaced = 0;
}

/// Starts from a page of links, finds the sites on it that coordinate
/// repeaters, visits each one's page and the few pages of it that look like
/// listings, and writes what it can read to a facts tree. What it meets and
/// can't read goes to a [Ledger].
///
/// It reads each site apart -- one site's repeaters are written under that
/// site's name, so any site can be taken out -- and keeps to the pages the
/// [Fetcher] allows: nothing disallowed or blocked is asked for.
class Scanner {
  Scanner({
    required this.fetcher,
    required this.tree,
    required this.ledger,
    this.renderer,
    this.placer,
    Map<String, OwnerLink>? ownerLinks,
    this.log,
    this.onCheckpoint,
  }) : ownerLinks = ownerLinks ?? {};

  final Fetcher fetcher;
  final FactsTree tree;
  final Ledger ledger;

  /// If given, a page that looks to need its scripts run ([ParsedPage.wantsScripts])
  /// is read again through it, once, and what it shows is what's read.
  final Renderer? renderer;

  /// Where a repeater given with no callsign goes ([writeRows]); without
  /// one, such a repeater isn't written.
  final Placer? placer;

  /// By site, what its last writing came to, and what it noted. A site is
  /// written again after each of its pages, all of it, so only the last
  /// writing's notes are its own; they go in [ledger] when the run ends.
  final _written = <String, WriteTally>{};
  final _writingNotes = <String, Ledger>{};

  /// Where progress goes, a line at a time.
  final void Function(String line)? log;

  /// By callsign, the websites coordinators' pages link beside a repeater's
  /// owner: what the club finder joins to the licence records. Starts from
  /// what an earlier scan found, so a scan that skips a site keeps its links.
  final Map<String, OwnerLink> ownerLinks;

  /// Called after the seed and after each site, once its facts are written:
  /// where whatever else a scan keeps (the coordinators, the ledger) is
  /// saved, so that an interrupted scan has lost at most the site it was on.
  final void Function()? onCheckpoint;

  /// Sites whose repeaters have changed since they were last written.
  final _dirty = <String>{};

  /// By site, then by repeater: what the site said, with the pages it said
  /// it on.
  final _found = <String, Map<String, (RepeaterRow, List<Evidence>)>>{};

  Future<ScanReport> run(ScanOptions options, {ScanReport? into}) async {
    final report = into ?? ScanReport();
    final seen = <String>{};

    final seed = await _read(options.seed, report, seen);
    if (seed == null) {
      log?.call('The seed could not be read.');
      return report;
    }
    report.coordinators.addAll(findCoordinators(seed.page));
    log?.call(
      '${report.coordinators.length} coordinator sites linked from the seed.',
    );
    onCheckpoint?.call();

    final window = options.skipFreshWithin;
    final lastRead = window == null
        ? const <String, DateTime>{}
        : tree.latestBySource();

    final chosen = [
      for (final c in report.coordinators)
        if (options.only == null || options.only!.contains(c.site)) c,
    ];
    for (final coordinator in chosen.take(options.maxCoordinators)) {
      final last = lastRead[coordinator.site];
      if (window != null &&
          last != null &&
          DateTime.now().toUtc().difference(last) < window) {
        report.fresh.add(coordinator.site);
        log?.call('fresh    ${coordinator.site}  (read within $window)');
        continue;
      }
      report.visited.add(coordinator.site);
      final home = await _read(coordinator.url, report, seen);
      if (home == null) {
        onCheckpoint?.call();
        continue;
      }

      // Best first, and not only from the first page: a listing linked from
      // the second page is as good as one linked from the first. The site
      // is the host it was linked at and any it turned out to be.
      final sites = {coordinator.site, siteOf(home.page.url)};
      final pending = <(int, int, Uri)>[];
      var order = 0;
      void queue(ParsedPage page) {
        for (final c in listingCandidates(page, sites: sites, seen: seen)) {
          if (pending.any((p) => p.$3 == c.url)) continue;
          pending.add((c.score, order++, c.url));
        }
        pending.sort((a, b) {
          final byScore = b.$1.compareTo(a.$1);
          return byScore != 0 ? byScore : a.$2.compareTo(b.$2);
        });
      }

      queue(home.page);
      var budget = options.maxPagesPerSite - 1;
      while (budget > 0 && pending.isNotEmpty) {
        final next = pending.removeAt(0);
        if (seen.contains(next.$3.removeFragment().toString())) continue;
        budget--;
        final read = await _read(next.$3, report, seen);
        if (read == null) continue;
        sites.add(siteOf(read.page.url));
        queue(read.page);
      }
      _flush();
      onCheckpoint?.call();
    }

    _flush();
    _tally(report);
    onCheckpoint?.call();
    return report;
  }

  /// Reads each of [pages] as a listing of repeaters, as it is: nothing is
  /// looked for beyond them. For a source that is one page a state or a
  /// country, whose pages are known from a page that links to them.
  Future<ScanReport> readPages(Iterable<Uri> pages, {ScanReport? into}) async {
    final report = into ?? ScanReport();
    final seen = <String>{};
    for (final page in pages) {
      if (seen.contains(page.removeFragment().toString())) continue;
      await _read(page, report, seen);
      _flush();
      onCheckpoint?.call();
    }
    _tally(report);
    onCheckpoint?.call();
    return report;
  }

  /// Fetches [url], notes what's on it, and returns the page; or says why
  /// not.
  Future<({Fetched fetched, ParsedPage page})?> _read(
    Uri url,
    ScanReport report,
    Set<String> seen, {
    int refreshes = 0,
  }) async {
    seen.add(url.removeFragment().toString());
    final outcome = await fetcher.get(url);
    switch (outcome) {
      case NotFetched(:final reason):
        report.skipped.update(reason.name, (n) => n + 1, ifAbsent: () => 1);
        ledger.note(
          'skipped-page',
          reason.name,
          page: url,
          example: outcome.detail,
        );
        log?.call('skipped  $url  (${outcome.detail})');
        return null;
      case Fetched():
        seen.add(outcome.url.removeFragment().toString());
        report.pagesRead++;
        var fetched = outcome;
        var page = ParsedPage(outcome.body, outcome.url);
        final browser = renderer;
        if (browser != null && page.wantsScripts) {
          log?.call('render   ${outcome.url}  (needs its scripts)');
          final shown = await browser.render(outcome.url);
          for (final no in browser.lastRefusals) {
            log?.call('refused  ${no.url}  (${no.detail})');
            ledger.note(
              'render-refused',
              no.reason.name,
              page: outcome.url,
              example: '${no.url.host}${no.url.path}: ${no.detail}',
            );
          }
          switch (shown) {
            case Fetched():
              report.rendered++;
              fetched = shown;
              page = ParsedPage(shown.body, shown.url);
              seen.add(shown.url.removeFragment().toString());
            case NotFetched():
              ledger.note(
                'render-failed',
                shown.reason.name,
                page: outcome.url,
                example: shown.detail,
              );
              log?.call('render   ${outcome.url}  failed (${shown.detail})');
          }
        }
        _note(page, fetched, report);
        // A page that only sends the browser on is followed, through the
        // fetcher, so the block list and robots.txt are asked of where it
        // sends us as of any other address.
        final onward = page.metaRefresh;
        if (onward != null &&
            refreshes < 3 &&
            page.visibleText.length < 200 &&
            !seen.contains(onward.removeFragment().toString())) {
          log?.call('refresh  $url  ->  $onward');
          return _read(onward, report, seen, refreshes: refreshes + 1);
        }
        return (fetched: fetched, page: page);
    }
  }

  /// Reads [page]'s repeater tables into what's been found, and notes in
  /// the ledger the structured things it can't capture.
  void _note(ParsedPage page, Fetched fetched, ScanReport report) {
    final site = siteOf(page.url);
    var here = 0;
    for (final table in page.tables) {
      report.tablesSeen++;
      final reading = readRepeaterTable(table, page: page.url, ledger: ledger);
      if (reading.repeaters.isNotEmpty) report.tablesRead++;
      for (final row in [...reading.repeaters, ...reading.unidentified]) {
        here++;
        final key = rowKey(row);
        final known = (_found[site] ??= {})[key];
        final evidence = Evidence(
          url: page.url,
          retrievedAt: fetched.fetchedAt,
        );
        _dirty.add(site);
        final link = row.ownerUrl;
        final call = row.callsign?.toUpperCase();
        if (link != null && call != null && siteOf(link) != site) {
          ownerLinks[call] ??= OwnerLink(
            callsign: call,
            url: link,
            page: page.url,
            owner: row.owner,
          );
        }
        if (known == null) {
          _found[site]![key] = (row, [evidence]);
        } else {
          known.$1.fillFrom(row);
          if (!known.$2.any((e) => e.url == evidence.url)) {
            known.$2.add(evidence);
          }
        }
      }
    }
    log?.call('read     ${page.url}  ($here repeaters)');

    for (final link in page.dataFileLinks) {
      ledger.note(
        'data-file',
        ParsedPage.dataFileType(link.url)!,
        page: page.url,
        example: link.url.path,
      );
    }
    for (final data in page.embeddedData) {
      ledger.note(
        'embedded-json',
        data.type,
        page: page.url,
        example: '${data.bytes} bytes',
      );
    }
    for (final frame in page.frames) {
      // A frame of the site's own is a page of it, which is read; one from
      // elsewhere is another site's, which isn't, and is noted.
      if (siteOf(frame) == site) continue;
      ledger.note('frame', frame.host, page: page.url, example: frame.path);
    }
    if (page.probablyNeedsScripts) {
      ledger.note('needs-scripts', 'content built by script', page: page.url);
    }
    if (page.hasCopyingNotice) {
      ledger.note('copying-notice', 'a notice against copying', page: page.url);
    }
    for (final link in page.termsLinks) {
      ledger.note(
        'terms-link',
        link.text,
        page: page.url,
        example: link.url.toString(),
      );
    }
    if (page.mailtoCount > 0) {
      ledger.note(
        'contact-email',
        'mail links (addresses not kept)',
        page: page.url,
        example: '${page.mailtoCount}',
      );
    }
    for (final line in page.frequencyLines) {
      ledger.note(
        'frequency-text',
        'repeaters as lines of text',
        page: page.url,
        example: line,
      );
    }
  }

  /// Writes to the facts tree the repeaters of every site that has changed
  /// since it was last written, each in a file of its own.
  void _flush() {
    for (final site in _dirty.toList()) {
      final notes = Ledger();
      _written[site] = writeRows(
        tree,
        site,
        _found[site]!.values,
        placer: placer,
        ledger: notes,
      );
      _writingNotes[site] = notes;
    }
    _dirty.clear();
  }

  /// Counts what was found, for the report: by site, and how many have an
  /// input or offset, a tone, both, and an expired coordination.
  void _tally(ScanReport report) {
    report
      ..inferred = 0
      ..unidentified = 0
      ..unplaced = 0;
    _writingNotes.values.forEach(ledger.addAll);
    _writingNotes.clear();
    for (final tally in _written.values) {
      report.inferred += tally.inferred;
      report.unidentified += tally.unidentified;
      report.unplaced += tally.unplaced;
    }
    for (final MapEntry(key: site, value: found) in _found.entries) {
      // A repeater with no callsign counts where it was written somewhere.
      final repeaters = [
        for (final (row, _) in found.values)
          if (row.callsign != null || placer != null) row,
      ];
      report.repeaters[site] =
          repeaters.length -
          (placer == null ? 0 : _written[site]?.unplaced ?? 0);
      for (final row in repeaters) {
        if (row.inputHz != null) report.withInput++;
        if (row.accessTone != null) report.withTone++;
        if (row.inputHz != null && row.accessTone != null) {
          report.withBoth++;
          report.bothBySite.update(site, (n) => n + 1, ifAbsent: () => 1);
        }
        if (row.coordination?.expired == true) {
          report.expired++;
          report.expiredBySite.update(site, (n) => n + 1, ifAbsent: () => 1);
        }
      }
    }
  }
}

/// The coordinators as a file (`data/coordinators.yaml`): who they are,
/// where they were linked and under what sections, and how they were
/// found. Values are JSON, which is also YAML.
String coordinatorsYaml(
  List<Coordinator> coordinators, {
  required Uri seed,
  required DateTime on,
}) {
  String q(Object value) => jsonEncode(value);
  if (coordinators.isEmpty) return 'coordinators: []\n';
  final day = on.toUtc().toIso8601String().substring(0, 10);
  final out = StringBuffer('coordinators:\n');
  for (final c in coordinators) {
    final regions = c.regions.toList()..sort();
    out
      ..writeln('  - site: ${q(c.site)}')
      ..writeln('    name: ${q(c.name)}')
      ..writeln('    url: ${q(c.url.toString())}')
      ..writeln('    regions: ${q(regions)}')
      ..writeln(
        '    found: {"via": "scan", "on": ${q(day)}, "detail": ${q(seed.toString())}}',
      );
  }
  return out.toString();
}

/// Runs a scan from [seed] and writes its three files under [out]:
/// `facts/` (the facts tree), `coordinators.yaml` and `uncaptured.yaml`.
Future<ScanReport> scanTo(
  Directory out, {
  required Fetcher fetcher,
  required ScanOptions options,
  Renderer? renderer,
  Placer? placer,
  void Function(String line)? log,
}) async {
  final ledger = Ledger();
  final report = ScanReport();
  out.createSync(recursive: true);
  final linksFile = File('${out.path}/owner_links.yaml');
  final ownerLinks = {
    if (linksFile.existsSync())
      for (final l in parseOwnerLinks(linksFile.readAsStringSync()))
        l.callsign: l,
  };
  void save() {
    linksFile.writeAsStringSync(encodeOwnerLinks(ownerLinks.values));
    File('${out.path}/coordinators.yaml').writeAsStringSync(
      coordinatorsYaml(
        report.coordinators,
        seed: options.seed,
        on: DateTime.now(),
      ),
    );
    File('${out.path}/uncaptured.yaml').writeAsStringSync(ledger.toYaml());
  }

  final scanner = Scanner(
    fetcher: fetcher,
    tree: FactsTree(Directory('${out.path}/facts')),
    ledger: ledger,
    renderer: renderer,
    placer: placer,
    ownerLinks: ownerLinks,
    log: log,
    onCheckpoint: save,
  );
  return scanner.run(options, into: report);
}
