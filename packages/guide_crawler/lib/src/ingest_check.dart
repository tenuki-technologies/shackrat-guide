import 'package:guide_data/facts_tree.dart';

import 'fetcher.dart';
import 'page.dart';

/// Whether a table a person copied from [page] may be taken as [source]'s
/// facts: null if so, or why not (#715).
///
/// **If our crawler couldn't fetch it, a person doesn't copy it for us.**
/// `ingest-table` is for a page the crawler may fetch but can't read -- a
/// table a script builds from the site's own data, say -- and never a way
/// round what stops the crawler: the block list, a robots.txt that says no,
/// or a site that answers a program with a challenge. So the page is fetched
/// here exactly as a scan would fetch it, and refused if:
///
/// - it isn't on [source]'s site (its host or a subdomain), since the facts
///   would be credited to a site that didn't serve them;
/// - the fetcher won't or can't get it: blocked, disallowed, an error status
///   (a bot challenge is a 403 or 503), not a page, too large, no answer;
/// - it has a frame from another site, since the table may well come from
///   there. That's how a page passed before this check existed: its list
///   was a frame from a host that answers programs with a bot challenge.
///   The frame's own address can be given instead, and is checked in turn.
///
/// One page request (and the site's robots.txt, if the fetcher hasn't read
/// it yet), at the fetcher's pace.
Future<String?> ingestRefusal(
  Fetcher fetcher, {
  required Uri page,
  required String source,
}) async {
  final site = normalizeSourceName(source);
  if (!_onSite(page.host, site)) {
    return '${page.host} is not on $site: the facts would be credited to a '
        "site that didn't serve them";
  }
  final outcome = await fetcher.get(page);
  switch (outcome) {
    case NotFetched(:final reason, :final detail):
      return 'our crawler could not fetch $page (${reason.name}: $detail), '
          'so it is not taken from a copy either';
    case Fetched(:final url, :final body):
      if (!_onSite(url.host, site)) {
        return '$page leads to ${url.host}, which is not on $site';
      }
      for (final frame in ParsedPage(body, url).frames) {
        if (!_onSite(frame.host, site)) {
          return '$page has a frame from ${frame.host}, which the table may '
              'come from: give that address as --page, and it is checked '
              'in turn';
        }
      }
      return null;
  }
}

/// Whether [host] is [site] or a subdomain of it, ignoring case and a
/// leading `www.`, as source names do.
bool _onSite(String host, String site) {
  var name = host.toLowerCase();
  if (name.endsWith('.')) name = name.substring(0, name.length - 1);
  if (name.startsWith('www.')) name = name.substring(4);
  return name == site || name.endsWith('.$site');
}
