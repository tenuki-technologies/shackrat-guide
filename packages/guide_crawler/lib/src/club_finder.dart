import 'dart:convert';
import 'dart:io';

import 'package:yaml/yaml.dart';

import 'club_site.dart';
import 'club_store.dart';
import 'clubs.dart';
import 'fetcher.dart';

/// A club's website as a coordinator's page gave it: the link in a repeater's
/// owner (or website) column, kept with the repeater's callsign, which is
/// what it's joined to the licence records by.
class OwnerLink {
  const OwnerLink({
    required this.callsign,
    required this.url,
    required this.page,
    this.owner,
  });

  /// The repeater's, upper case.
  final String callsign;

  /// The owner's website, as linked.
  final Uri url;

  /// The coordinator's page the link was on.
  final Uri page;

  /// What the owner column said beside it, if anything.
  final String? owner;
}

/// [links] as `owner_links.yaml`, by callsign, in double-quoted JSON (which
/// is also YAML) so that nothing needs escaping.
String encodeOwnerLinks(Iterable<OwnerLink> links) {
  final sorted = links.toList()
    ..sort((a, b) => a.callsign.compareTo(b.callsign));
  if (sorted.isEmpty) return 'owner_links: []\n';
  String q(String s) => jsonEncode(s);
  final out = StringBuffer('owner_links:\n');
  for (final l in sorted) {
    out
      ..writeln('  - callsign: ${q(l.callsign)}')
      ..writeln('    url: ${q(l.url.toString())}')
      ..writeln('    page: ${q(l.page.toString())}');
    if (l.owner != null) out.writeln('    owner: ${q(l.owner!)}');
  }
  return out.toString();
}

List<OwnerLink> parseOwnerLinks(String yaml) {
  final Object? document = loadYaml(yaml);
  if (document is! YamlMap || document['owner_links'] is! YamlList) {
    return const [];
  }
  return [
    for (final item in document['owner_links'] as YamlList)
      if (item is YamlMap &&
          Uri.tryParse('${item['url']}') != null &&
          Uri.tryParse('${item['page']}') != null)
        OwnerLink(
          callsign: '${item['callsign']}',
          url: Uri.parse('${item['url']}'),
          page: Uri.parse('${item['page']}'),
          owner: item['owner'] is String ? item['owner'] as String : null,
        ),
  ];
}

/// An organisation that holds an active amateur licence, as the FCC lists it:
/// **only what a club's record may say** -- its name, callsign, city and
/// state. Nothing else in the record is read into this.
class FccClub {
  const FccClub({
    required this.callsign,
    required this.name,
    this.city,
    this.state,
  });

  final String callsign;
  final String name;
  final String? city;
  final String? state;
}

/// The organisations (not individuals) with an active amateur licence, from
/// the FCC's weekly `l_amat.zip` unpacked in [directory] (`EN.dat` and
/// `HD.dat`).
///
/// **The layout is as the data shows it, not as the FCC's definitions say**
/// (fcc.gov won't send them to a program; docs/GUIDE.md): `|`-separated,
/// `HD.dat` has the call sign in its fifth field and the licence status in
/// its sixth (`A` is active); `EN.dat` has the call sign in its fifth, the
/// name in its eighth, the city and state in its seventeenth and
/// eighteenth, and the applicant type in its twenty-fourth, where `B` is an
/// organisation. Other fields -- an individual's name, an address, a phone
/// number, an attention line -- are never looked at.
Map<String, FccClub> readFccClubs(Directory directory) {
  final active = <String>{};
  for (final line in _lines(File('${directory.path}/HD.dat'))) {
    final f = line.split('|');
    if (f.length > 5 && f[5] == 'A') active.add(f[4]);
  }
  final clubs = <String, FccClub>{};
  for (final line in _lines(File('${directory.path}/EN.dat'))) {
    final f = line.split('|');
    if (f.length < 24 || f[23] != 'B' || !active.contains(f[4])) continue;
    final name = f[7].trim();
    if (name.isEmpty) continue;
    clubs[f[4]] = FccClub(
      callsign: f[4],
      name: name,
      city: f[16].trim().isEmpty ? null : f[16].trim(),
      state: f[17].trim().isEmpty ? null : f[17].trim(),
    );
  }
  return clubs;
}

Iterable<String> _lines(File file) sync* {
  // Latin-1: the files aren't UTF-8, and nothing here depends on accents.
  yield* const LineSplitter().convert(latin1.decode(file.readAsBytesSync()));
}

/// Hosts that are a service and not a club's site: social networks, mailing
/// lists, directories, shorteners. A link to one isn't a club's own site,
/// which is what the crawler starts from.
///
/// **Not the site builders** (Google Sites, Wix, Weebly, WordPress.com,
/// Blogger): a club's website is as much its own there as on a domain it
/// pays for, and many clubs have no other. (The first list had them, and
/// missed a club whose only site was a Google Sites page, 16 Oct 2026.) A
/// page on one is kept like any other: only if it shows it's the club's.
const _notOwnSites = {
  'facebook.com',
  'fb.com',
  'twitter.com',
  'x.com',
  'instagram.com',
  'youtube.com',
  'youtu.be',
  'linkedin.com',
  'groups.io',
  'groups.google.com',
  'meetup.com',
  'linktr.ee',
  'qrz.com',
  'repeaterbook.com',
  'arrl.org',
  'wikipedia.org',
  'www.google.com',
  'maps.google.com',
  'docs.google.com',
  'drive.google.com',
  'bit.ly',
  'tinyurl.com',
};

/// Whether [url] is on a service's host (or one of its subdomains) rather
/// than a club's own.
bool isServiceHost(Uri url) {
  final host = url.host.toLowerCase();
  return _notOwnSites.any((s) => host == s || host.endsWith('.$s'));
}

/// What came of looking for one club's website.
class ClubFinding {
  const ClubFinding(this.club, {this.skipped});

  /// The club, if one was found.
  final Club? club;

  /// Why not, if not.
  final String? skipped;
}

/// Joins the coordinators' owner links to the FCC's club records by
/// callsign, and keeps each club whose website can be read.
///
/// A repeater is usually licensed to the club that owns it, so the repeater's
/// callsign is the club's, and the website its coordinator links beside it
/// is the club's. Each is then fetched -- through [fetcher], so the block
/// list, robots.txt and the pace apply -- and kept only if it answers as a
/// web page. The detail says whether the page also mentions the callsign,
/// which is the stronger evidence, and which coordinator page said so.
class ClubFinder {
  ClubFinder({required this.fetcher, this.log});

  final Fetcher fetcher;
  final void Function(String line)? log;

  /// [links] joined to [fccClubs]; a club at a site already in [known]
  /// (`CALLSIGN site`, as [ClubTree.key] makes them) is left. At most [limit] are tried, if given. [onFound] is called
  /// with each club as it's kept, so a long run can be saved as it goes.
  Future<List<ClubFinding>> find({
    required Iterable<OwnerLink> links,
    required Map<String, FccClub> fccClubs,
    required DateTime on,
    Set<String> known = const {},
    int? limit,
    void Function(Club club)? onFound,
  }) async {
    final findings = <ClubFinding>[];
    final tried = <String>{};
    var attempts = 0;
    for (final link in links) {
      final call = link.callsign.toUpperCase();
      final fcc = fccClubs[call];
      if (fcc == null ||
          known.contains(ClubTree.key(call, link.url)) ||
          !tried.add(ClubTree.key(call, link.url))) {
        continue;
      }
      if (isServiceHost(link.url)) {
        findings.add(
          ClubFinding(null, skipped: '$call: a service, not a site'),
        );
        continue;
      }
      if (limit != null && attempts >= limit) break;
      attempts++;
      final outcome = await fetcher.get(link.url);
      switch (outcome) {
        case NotFetched():
          log?.call('skipped  $call  ${link.url}  (${outcome.detail})');
          findings.add(
            ClubFinding(null, skipped: '$call: ${outcome.reason.name}'),
          );
        case Fetched():
          final site = await followMoves(fetcher, outcome);
          final mentions = RegExp(
            '(^|[^A-Za-z0-9])${RegExp.escape(call)}(\$|[^A-Za-z0-9])',
            caseSensitive: false,
          ).hasMatch(site.page.visibleText);
          final club = Club(
            name: fcc.name,
            callsign: call,
            website: site.address,
            city: fcc.city,
            region: fcc.state,
            country: 'US',
            found: Found(
              via: 'coordinator-link',
              on: on,
              detail: [
                'linked beside ${link.callsign} on ${link.page}',
                ?site.how,
                mentions
                    ? 'the site names the callsign'
                    : 'the site does not name the callsign',
              ].join('; '),
            ),
          );
          log?.call(
            'found    $call  ${fcc.name}  ${club.website}'
            '${mentions ? '' : '  (callsign not on the page)'}',
          );
          findings.add(ClubFinding(club));
          onFound?.call(club);
      }
    }
    return findings;
  }
}
