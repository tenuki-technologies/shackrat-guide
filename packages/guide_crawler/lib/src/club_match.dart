import 'club_finder.dart';
import 'page.dart';

/// Words that don't tell one club from another.
const _generic = {
  'the',
  'of',
  'and',
  'inc',
  'incorporated',
  'club',
  'amateur',
  'radio',
  'ham',
  'association',
  'assn',
  'assoc',
  'society',
  'group',
  'corp',
  'co',
  'for',
  'at',
  'in',
};

/// The words of [name], lower case, letters and digits only.
List<String> nameWords(String name) => [
  for (final w in name.toLowerCase().split(RegExp(r'[^a-z0-9]+')))
    if (w.isNotEmpty) w,
];

/// The words of [name] that distinguish it: not "amateur radio club" and the
/// like.
List<String> distinctiveWords(String name) => [
  for (final w in nameWords(name))
    if (!_generic.contains(w) && w.length >= 3) w,
];

/// The short forms clubs write their names in, and what they stand for. A
/// list of clubs links "Rappahannock Valley ARC" where the FCC has
/// "Rappahannock Valley Amateur Radio Club" (arrlva.com, 16 Oct 2026).
const _shortForms = {
  'arc': ['amateur', 'radio', 'club'],
  'ars': ['amateur', 'radio', 'society'],
  'ara': ['amateur', 'radio', 'association'],
  'arl': ['amateur', 'radio', 'league'],
  'arg': ['amateur', 'radio', 'group'],
  'rc': ['radio', 'club'],
  'assn': ['association'],
  'assoc': ['association'],
  'soc': ['society'],
};

/// [name] as one comparable string: its words in order, run together, with
/// short forms written out. "W2ZQ Delaware Valley Radio Assn., Inc." and
/// "delaware valley radio association" are alike once the little words
/// are gone, as are "Example Valley ARC" and "Example Valley Amateur Radio
/// Club".
String comparableName(String name) => [
  for (final w in nameWords(name))
    if (w != 'inc' && w != 'incorporated' && w != 'the')
      ...(_shortForms[w] ?? [w]),
].join(' ');

/// Whether [page] shows it belongs to [club], and how: it names the club's
/// callsign (on a page about radio), or it names the club -- two or more of
/// the words that tell its name from others'. Null if it shows neither.
///
/// A callsign alone isn't enough: it's a short string, and a page that only
/// lists callsigns, or a stranger's, would show it. The page must also talk
/// about radio.
String? clubEvidence(ParsedPage page, FccClub club) {
  final text = '${page.title} ${page.visibleText}'.toLowerCase();
  final call = RegExp.escape(club.callsign.toLowerCase());
  final aboutRadio = RegExp(
    r'\b(amateur|ham radio|radio club|repeater|arrl|licen[sc]e)\b',
  ).hasMatch(text);
  if (aboutRadio && RegExp('(^|[^a-z0-9])$call(\$|[^a-z0-9])').hasMatch(text)) {
    return 'the site names the callsign';
  }
  final words = distinctiveWords(club.name);
  if (aboutRadio &&
      words.length >= 2 &&
      words.every((w) => RegExp('(^|[^a-z0-9])$w').hasMatch(text))) {
    return "the site names the club's name";
  }
  return null;
}

/// Top-level domains tried, in order, for a club's likely address: the
/// common ones first, then the ones clubs and radio people use.
const guessTlds = [
  'org',
  'com',
  'net',
  'club',
  'radio',
  'us',
  'info',
  'io',
  'online',
  'site',
  'xyz',
];

/// The addresses [club] might be at, most likely first, as host names with
/// no `www.`: its callsign, then the initials of its name, then its name
/// run together (short ones only), under [tlds].
List<String> guessHosts(FccClub club, {List<String> tlds = guessTlds}) {
  final hosts = <String>[];
  void add(String label, Iterable<String> under) {
    if (label.length < 3 || label.length > 40) return;
    for (final tld in under) {
      final host = '$label.$tld';
      if (!hosts.contains(host)) hosts.add(host);
    }
  }

  add(club.callsign.toLowerCase(), tlds);

  final words = nameWords(
    club.name,
  ).where((w) => w != 'the' && w != 'of' && w != 'and' && w != 'inc').toList();
  // Initials, once with "amateur radio club" and the like in them
  // (rvarc), which is how clubs tend to write themselves.
  final initials = words.map((w) => w[0]).join();
  if (words.length >= 3) add(initials, tlds);
  final joined = words.join();
  if (words.length >= 2 && joined.length <= 32) {
    add(joined, const ['org', 'com', 'net']);
  }
  return hosts;
}
