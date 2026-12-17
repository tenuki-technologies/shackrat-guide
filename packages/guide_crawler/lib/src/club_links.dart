import 'club_finder.dart';
import 'club_match.dart';
import 'club_site.dart';
import 'club_store.dart';
import 'clubs.dart';
import 'fetcher.dart';
import 'page.dart';

/// Finds clubs' websites on pages that list them: a club's own links page,
/// an ARRL section's or division's list of clubs, a coordinator's.
///
/// **Every link on a [hub] page to another site is read** (but for a
/// service's, and a known club's home page), and the page it leads to says
/// whose it is. Two things make a club a candidate for the page: the link
/// itself -- the callsign in its text, address or path, or its text being
/// the club's name, short forms written out ("Example Valley ARC") -- and
/// what the page says it is: a callsign or a club's name in its title, its
/// headings or its address ([clubsNamedBy]). A candidate is **kept only if
/// the page shows it's the club's** ([clubEvidence]), as for a guess: a
/// list's word that a link is a club's isn't taken for it.
///
/// A page that says the site has moved is followed to where it says
/// ([followMoves]), and the new site kept. (The first version read only the
/// links whose text matched a club's name exactly, and stopped at the page
/// they led to; it missed `qsl.net/rvarc`, linked from arrlva.com as
/// "Rappahannock Valley ARC", and the move from there to rvarc.club, 16 Oct
/// 2026.)
///
/// Every page, hub or club, is read through the [Fetcher]: the block list,
/// robots.txt and the pace apply. Links aren't followed further than that,
/// except when [hubsOf] is asked for a club's own site, which looks for its
/// links page.
class ClubLinkFollower {
  ClubLinkFollower({required this.fetcher, required this.fccClubs, this.log})
    : _byName = _indexNames(fccClubs.values);

  final Fetcher fetcher;
  final Map<String, FccClub> fccClubs;
  final void Function(String line)? log;
  final Map<String, List<FccClub>> _byName;

  static Map<String, List<FccClub>> _indexNames(Iterable<FccClub> clubs) {
    final index = <String, List<FccClub>>{};
    for (final club in clubs) {
      (index[comparableName(club.name)] ??= []).add(club);
    }
    return index;
  }

  /// Callsigns as US amateur ones are: one or two letters, a digit, one to
  /// three letters.
  static final _callsign = RegExp(
    r'(?<![A-Z0-9])[AKNW][A-Z]?[0-9][A-Z]{1,3}(?![A-Z0-9])',
  );

  void _addCallsigns(String text, List<FccClub> to) {
    for (final match in _callsign.allMatches(text.toUpperCase())) {
      final club = fccClubs[match.group(0)];
      if (club != null && !to.contains(club)) to.add(club);
    }
  }

  /// The FCC clubs that [link] could be a link to: by a callsign in its
  /// text, address or path, or by its text being a club's name.
  List<FccClub> clubsFor(PageLink link) {
    final found = <FccClub>[];
    _addCallsigns('${link.text} ${link.url.host} ${link.url.path}', found);
    final named = _byName[comparableName(link.text)];
    // A name two clubs share says nothing.
    if (named != null && named.length == 1 && !found.contains(named.single)) {
      found.add(named.single);
    }
    return found;
  }

  /// The FCC clubs that [page] says it is: a callsign in its title or its
  /// address, or a club's whole name in its title or a heading
  /// ("Rappahannock Valley Amateur Radio Club Home Page"). Only what a page
  /// says of itself, not what it mentions: a links page names other clubs
  /// in its text, and isn't theirs.
  ///
  /// A callsign in a heading isn't taken: headings are also a page's news
  /// and events, and a callsign is short and common there. (usislands.org
  /// was taken for W2PE's from an event headed with the callsign a visitor
  /// operated under, 16 Oct 2026.) A whole club name is long and particular
  /// enough.
  List<FccClub> clubsNamedBy(ParsedPage page) {
    final found = <FccClub>[];
    final said = [page.title, ...page.headings.take(10)];
    _addCallsigns('${page.title} ${page.url.host} ${page.url.path}', found);
    final texts = [for (final t in said) ' ${comparableName(t)} '];
    for (final MapEntry(key: name, value: clubs) in _byName.entries) {
      // A name two clubs share says nothing, and a name of only generic
      // words ("radio club") says nothing much.
      if (clubs.length != 1 || distinctiveWords(name).isEmpty) continue;
      if (name.split(' ').length < 3) continue;
      if (texts.any((t) => t.contains(' $name ')) &&
          !found.contains(clubs.single)) {
        found.add(clubs.single);
      }
    }
    return found;
  }

  /// Reads each page in [hubs] and every page it links to on another site,
  /// and keeps the clubs found there that aren't in [known] (`CALLSIGN
  /// site`, as [ClubTree.key] makes them) -- a club may be found at more
  /// than one site; returns the clubs found, each given to [onFound] as it
  /// is.
  Future<List<Club>> run({
    required Iterable<Uri> hubs,
    required DateTime on,
    Set<String> known = const {},
    void Function(Club club)? onFound,
  }) async {
    final found = <Club>[];
    final have = {...known};
    final knownSites = {for (final key in known) key.split(' ').last};
    final triedUrls = <String>{};
    for (final hub in hubs) {
      final outcome = await fetcher.get(hub);
      if (outcome is! Fetched) {
        log?.call('hub      $hub  (${(outcome as NotFetched).detail})');
        continue;
      }
      final page = ParsedPage(outcome.body, outcome.url);
      final here = siteOf(outcome.url);
      var read = 0;
      for (final link in page.links) {
        if (siteOf(link.url) == here || isServiceHost(link.url)) continue;
        if (!triedUrls.add('${link.url}')) continue;
        final hinted = clubsFor(link);
        // A club already kept at this site needn't be read again; nor need
        // the home page of a site kept for some club. A deeper page of a
        // known site (qsl.net/rvarc, where qsl.net is kept for another
        // club) may be a different club's.
        if (hinted.isNotEmpty &&
            hinted.every(
              (c) => have.contains(ClubTree.key(c.callsign, link.url)),
            )) {
          continue;
        }
        if (hinted.isEmpty &&
            knownSites.contains(ClubTree.siteName(link.url)) &&
            (link.url.path.isEmpty || link.url.path == '/')) {
          continue;
        }
        read++;
        final first = await fetcher.get(link.url);
        if (first is! Fetched || isServiceHost(first.url)) continue;
        final site = await followMoves(fetcher, first);
        final candidates = [...hinted];
        for (final p in site.pages) {
          for (final club in clubsNamedBy(p)) {
            if (!candidates.contains(club)) candidates.add(club);
          }
        }
        for (final club in candidates) {
          if (have.contains(ClubTree.key(club.callsign, site.address))) {
            continue;
          }
          final evidence = site.evidenceFor(club);
          if (evidence == null) continue;
          have.add(ClubTree.key(club.callsign, link.url));
          have.add(ClubTree.key(club.callsign, site.address));
          final result = Club(
            name: club.name,
            callsign: club.callsign,
            website: site.address,
            city: club.city,
            region: club.state,
            country: 'US',
            found: Found(
              via: 'club-link',
              on: on,
              detail: [
                'linked from ${outcome.url} as "${link.text}"',
                ?site.how,
                evidence,
              ].join('; '),
            ),
          );
          found.add(result);
          log?.call(
            'found    ${club.callsign}  ${club.name}  ${result.website}',
          );
          onFound?.call(result);
        }
      }
      log?.call('hub      ${outcome.url}  ($read links read)');
    }
    return found;
  }

  /// The pages of [club]'s own site that probably list other clubs: its
  /// home page, and the pages of its own it links to as links, resources,
  /// clubs or the like. Reads the home page (through the fetcher); none
  /// if it can't.
  Future<List<Uri>> hubsOf(Club club) async {
    final outcome = await fetcher.get(club.website);
    if (outcome is! Fetched) return const [];
    final page = ParsedPage(outcome.body, outcome.url);
    final here = siteOf(outcome.url);
    final hubs = <Uri>[outcome.url];
    final words = RegExp(
      r'\b(links?|resources?|clubs?|friends|related|neighbou?rs?|affiliates?)\b',
      caseSensitive: false,
    );
    for (final link in page.links) {
      if (siteOf(link.url) != here || hubs.contains(link.url)) continue;
      if (hubs.length >= 3) break;
      if (words.hasMatch(link.text) && link.text.length <= 40) {
        hubs.add(link.url);
      }
    }
    return hubs;
  }
}
