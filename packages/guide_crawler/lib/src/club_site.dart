import 'club_finder.dart';
import 'club_match.dart';
import 'fetcher.dart';
import 'page.dart';

/// A club's site as it was read: where it ended up, and the address to keep
/// for it.
class ClubSite {
  ClubSite._(this.address, this.outcome, this.pages, this.notes);

  /// The address to keep for the club: **as it was linked or tried**, not
  /// where a redirect took it. A club's own name (`rvarc.club`) is its
  /// address even when it forwards to a page on a site builder, which can
  /// change under it; the forward is noted in [how]. Where a page said the
  /// site had moved, it's the new address that page gave.
  final Uri address;

  /// The last page read.
  final Fetched outcome;

  /// Every page read on the way, the first first and [page] last.
  final List<ParsedPage> pages;

  final List<String> notes;

  /// The page the club's site ended on.
  ParsedPage get page => pages.last;

  /// How the site was reached, for a finding's detail: the redirects and
  /// the moves, or null where it was where it was linked.
  String? get how => notes.isEmpty ? null : notes.join('; ');

  /// Whether [club] shows on the site ([clubEvidence]): on the page it
  /// ended on, or else on a page that said the site had moved, which is
  /// the club's old site speaking for its new one.
  String? evidenceFor(FccClub club) {
    final here = clubEvidence(page, club);
    if (here != null) return here;
    for (final earlier in pages.reversed.skip(1)) {
      final there = clubEvidence(earlier, club);
      if (there != null) return '$there, on the page that says it moved';
    }
    return null;
  }
}

/// Words a page uses to say a site isn't here any more.
final _moved = RegExp(
  r"\b(has moved|have moved|we've moved|we have moved|site moved|moved to|"
  r'new (web ?site|site|home|address|location|url)|relocated)\b',
  caseSensitive: false,
);

/// Where [page] says its site has moved to, if it says so: a short page
/// that uses the words, and the first link off the site that isn't a
/// service. Null for a page that isn't such a notice -- a long page that
/// mentions a move in its news isn't one.
Uri? movedTo(ParsedPage page) {
  if (page.visibleText.length > 2000 || !_moved.hasMatch(page.visibleText)) {
    return null;
  }
  final here = siteOf(page.url);
  for (final link in page.links) {
    if (siteOf(link.url) != here && !isServiceHost(link.url)) return link.url;
  }
  return null;
}

/// [first], a club's page as fetched, followed where it says the site has
/// moved -- up to [maxMoves] times, each read through [fetcher] -- and with
/// the address to keep for it.
///
/// A page that says "the RVARC website has moved" and links the new one
/// is the old site of a club that's still about; the new site is the one
/// to keep (qsl.net/rvarc to rvarc.club, 16 Oct 2026). A move that can't
/// be read leaves the page it was on, and says so.
Future<ClubSite> followMoves(
  Fetcher fetcher,
  Fetched first, {
  int maxMoves = 2,
}) async {
  var address = first.requested.removeFragment();
  var outcome = first;
  final pages = [ParsedPage(first.body, first.url)];
  final notes = <String>[];
  void redirects(Fetched read) {
    if (!_sameAddress(read.requested, read.url)) {
      notes.add('it redirects to ${read.url.removeFragment()}');
    }
  }

  redirects(first);
  for (var move = 0; move < maxMoves; move++) {
    final to = movedTo(pages.last);
    if (to == null) break;
    final next = await fetcher.get(to);
    if (next is! Fetched || isServiceHost(next.url)) {
      notes.add('${pages.last.url} says it has moved to $to, not read');
      break;
    }
    notes.add('${pages.last.url} says it has moved to $to');
    redirects(next);
    address = to.removeFragment();
    outcome = next;
    pages.add(ParsedPage(next.body, next.url));
  }
  return ClubSite._(address, outcome, pages, notes);
}

/// Whether [a] and [b] are one address, an empty path being `/`.
bool _sameAddress(Uri a, Uri b) {
  Uri norm(Uri u) =>
      u.removeFragment().replace(path: u.path.isEmpty ? '/' : u.path);
  return norm(a) == norm(b);
}
