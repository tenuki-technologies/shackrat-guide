import 'page.dart';

/// A site that coordinates, or lists, repeaters, as a page of links found
/// it: where it was first linked, what it was called, and the sections it
/// was linked under (a state or a region).
class Coordinator {
  Coordinator(this.site, this.url, this.name);

  /// Its name as sites are compared: the host without `www.`.
  final String site;

  /// The first address it was linked at.
  final Uri url;

  /// What the first link said.
  final String name;

  /// The section labels it was linked under.
  final regions = <String>{};
}

final _coordinatorWords = RegExp(
  r'repeater|coordinat|council|spectrum|association|society|committee|relay|frequenc|freq\b',
  caseSensitive: false,
);

/// The sites a page links to that look like they coordinate repeaters, by
/// what their links say: other sites' links whose text names a repeater,
/// coordination, a council, a spectrum or relay association and the like.
/// Found by shape and never by whose they are, so the same reading works on
/// any page of links; a site linked more than once is one, with every
/// section it was linked under.
List<Coordinator> findCoordinators(ParsedPage page) {
  final here = siteOf(page.url);
  final found = <String, Coordinator>{};
  for (final link in page.links) {
    final site = siteOf(link.url);
    if (site == here || site.isEmpty || link.text.isEmpty) continue;
    if (!_coordinatorWords.hasMatch(link.text)) continue;
    final coordinator = found.putIfAbsent(
      site,
      () => Coordinator(site, link.url, link.text),
    );
    final region = link.context;
    if (region != null && region.isNotEmpty) coordinator.regions.add(region);
  }
  return found.values.toList();
}

/// What a page that *is* a listing is called, and what one that is only
/// *about* coordination is called. The first count for more: "how to
/// coordinate a repeater" has the same words as "repeater directory", and
/// isn't one.
final _strongWords = RegExp(
  r'directory|listing|roster|database|search|\blist\b|\bmap\b',
  caseSensitive: false,
);
final _mediumWords = RegExp(r'repeaters?', caseSensitive: false);
final _weakWords = RegExp(r'coordinat|frequenc', caseSensitive: false);
final _proseWords = RegExp(
  r'how[- ]?to|\bforms?\b|polic|procedure|faq|minutes|bylaws|\babout\b|news|'
  r'histor|\bplans?\b|who[- ]is|contact|member|officer|director(?!y)|calendar|'
  r'meeting|\bapply|application|renew|login',
  caseSensitive: false,
);

/// How much [text] looks like the name of a repeater listing.
int _listingScore(String text) =>
    3 * _strongWords.allMatches(text).length +
    2 * _mediumWords.allMatches(text).length +
    _weakWords.allMatches(text).length -
    3 * _proseWords.allMatches(text).length;

final _notListings = RegExp(
  r'log[- ]?(in|out)|register|cart|print|calendar|forum|facebook|twitter|donate|shop|store',
  caseSensitive: false,
);

final _sortKeys = RegExp(r'sort|order|dir|column|grid', caseSensitive: false);

/// Whether [url] is the same page as one already read, sorted another way:
/// the same path, with a query that is only about order. It has the same
/// table in a different order, and costs the site a request for nothing.
bool _isSortVariant(Uri url, Set<String> seen) {
  if (!url.hasQuery || url.queryParameters.isEmpty) return false;
  if (!url.queryParameters.keys.every(_sortKeys.hasMatch)) return false;
  for (final known in seen) {
    final other = Uri.tryParse(known);
    if (other != null &&
        other.host == url.host &&
        other.path == url.path &&
        (!other.hasQuery ||
            other.queryParameters.keys.every(_sortKeys.hasMatch))) {
      return true;
    }
  }
  return false;
}

/// A page that might be a repeater listing, and how likely.
class ListingCandidate {
  const ListingCandidate(this.score, this.url);

  final int score;
  final Uri url;
}

/// The pages of [page]'s site that look like repeater listings: links whose
/// text or address names a repeater, a directory, a frequency list and the
/// like, and aren't login pages, data files or what's [seen]. [sites] is
/// every host that counts as the same site -- the one linked, and the one
/// it turned out to be after a redirect -- so a page of it found on the
/// second hop is as good as one on the first.
///
/// A link to one thing by its id (`details?id=1407`) scores so low it's not
/// read: it's a page about one repeater, and the listing it came from has
/// that already.
List<ListingCandidate> listingCandidates(
  ParsedPage page, {
  required Set<String> sites,
  required Set<String> seen,
}) {
  final scored = <(int, int, Uri)>[];
  var order = 0;
  for (final link in page.links) {
    order++;
    if (!sites.contains(siteOf(link.url))) continue;
    if (ParsedPage.dataFileType(link.url) != null) continue;
    final key = link.url.removeFragment().toString();
    if (seen.contains(key)) continue;
    if (_isSortVariant(link.url, seen)) continue;
    // The link's own words and the last part of its address: a directory's
    // name is on every page beneath it, and says nothing about each.
    final leaf = link.url.pathSegments.lastWhere(
      (segment) => segment.isNotEmpty,
      orElse: () => '',
    );
    final haystack = '${link.text} $leaf';
    if (_notListings.hasMatch(haystack)) continue;
    var score = _listingScore(haystack);
    if (RegExp(r'(^|&)id=').hasMatch(link.url.query)) score -= 6;
    if (score <= 0) continue;
    scored.add((score, order, link.url.removeFragment()));
  }
  // A page that is only frames -- no words of its own -- is its frames: the
  // pages they load are the site, and the links are in them.
  if (page.visibleText.length < 300) {
    for (final frame in page.frames) {
      final key = frame.removeFragment().toString();
      if (!sites.contains(siteOf(frame)) || seen.contains(key)) continue;
      scored.add((1 + _listingScore(frame.path).clamp(0, 99), ++order, frame));
    }
  }
  scored.sort((a, b) {
    final byScore = b.$1.compareTo(a.$1);
    return byScore != 0 ? byScore : a.$2.compareTo(b.$2);
  });
  final result = <ListingCandidate>[];
  final chosen = <String>{};
  for (final (score, _, url) in scored) {
    if (chosen.add(url.toString())) result.add(ListingCandidate(score, url));
  }
  return result;
}

/// The best [limit] listing pages on [page]'s own site, best first.
List<Uri> findListingLinks(
  ParsedPage page, {
  required Set<String> seen,
  required int limit,
}) => [
  for (final c in listingCandidates(
    page,
    sites: {siteOf(page.url)},
    seen: seen,
  ).take(limit))
    c.url,
];
