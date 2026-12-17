import 'package:guide_data/guide_data.dart';

import 'correction.dart';
import 'listing.dart';

/// [text] safe in HTML, in an element or a quoted attribute.
String esc(Object? text) => '${text ?? ''}'
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

/// What the pages need to know about where they're served.
class SiteConfig {
  const SiteConfig({
    this.name = 'ShackRat Guide',
    this.dataRepository,
    this.contact,
    this.turnstileSiteKey,
    this.takingCorrections = true,
  });

  final String name;

  /// The data repository, `owner/name`, for links to it.
  final String? dataRepository;

  /// Where to write instead, for someone who'd rather not use the form: an
  /// address shown as given.
  final String? contact;

  /// The Turnstile widget's key, if the form is guarded by one.
  final String? turnstileSiteKey;

  /// Whether a correction becomes a pull request (false: shown, not sent).
  final bool takingCorrections;

  String get dataUrl => 'https://github.com/$dataRepository';
}

/// The credit asked for, as the site shows it.
const credit = 'Repeater data from ShackRat Guide, CC BY 4.0.';

/// The address of [entry]'s page.
String entryPath(Entry entry) => '/r/${entry.key}';

String layout(
  SiteConfig site,
  String title,
  String body, {
  bool turnstile = false,
}) =>
    '''
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${esc(title)} · ${esc(site.name)}</title>
<link rel="stylesheet" href="/style.css">
${turnstile ? '<script src="https://challenges.cloudflare.com/turnstile/v0/api.js" async defer></script>' : ''}
</head>
<body>
<header>
<a class="brand" href="/">${esc(site.name)}</a>
<nav><a href="/add">Add a repeater</a> <a href="/about">About</a></nav>
</header>
<main>
$body
</main>
<footer>
<p>$credit The code is free software under the GPL, version 3 or later.
<a href="/about#licences">Licences</a>${site.dataRepository == null ? '' : ' · <a href="${esc(site.dataUrl)}">The data on GitHub</a>'}</p>
</footer>
</body>
</html>
''';

String searchForm([String query = '']) =>
    '''
<form class="search" action="/search" method="get" role="search">
<label for="q">Callsign, frequency or place</label>
<div><input id="q" name="q" value="${esc(query)}" placeholder="W0TST, 146.94, Des Moines" autofocus>
<button type="submit">Find</button></div>
</form>
''';

String homePage(SiteConfig site, Listing listing) =>
    layout(site, 'Amateur radio repeaters', '''
<h1>Find a repeater</h1>
${searchForm()}
<p class="lede">An open directory of ${listing.length} amateur radio repeaters,
from what owners, clubs and coordinators publish themselves: every fact
with the page it was read from and when. Free for anyone to use, under
CC BY 4.0.</p>
<p>Something wrong, or missing? Every repeater's page has a
<strong>Suggest a correction</strong> button, and you can
<a href="/add">add one we don't have</a>. You don't need an account.</p>
''');

String searchPage(SiteConfig site, String query, List<Entry> results) {
  final rows = results.map(_row).join('\n');
  return layout(site, query.isEmpty ? 'Search' : query, '''
${searchForm(query)}
${query.isEmpty
      ? ''
      : results.isEmpty
      ? '<p>Nothing found for <strong>${esc(query)}</strong>. <a href="/add">Add it?</a></p>'
      : '''
<p>${results.length == 200 ? 'The first 200' : '${results.length}'} found.</p>
<table class="results">
<thead><tr><th>Callsign</th><th>Output</th><th>Input</th><th>Tone</th><th>Where</th></tr></thead>
<tbody>
$rows
</tbody>
</table>'''}
''');
}

String _row(Entry e) {
  final where = [e.city?.value, e.region?.value].whereType<String>().join(', ');
  return '<tr><td><a href="${esc(entryPath(e))}">${esc(e.callsign ?? 'unknown')}</a></td>'
      '<td>${megahertz(e.outputHz)}</td>'
      '<td>${e.input == null ? '' : _offset(e.input!.value, e.outputHz)}</td>'
      '<td>${e.accessTone == null ? '' : esc(describeTone(e.accessTone!.value))}</td>'
      '<td>${esc(where)}</td></tr>';
}

String _offset(int input, int output) {
  final kHz = (input - output) ~/ 1000;
  final sign = kHz > 0
      ? '+'
      : kHz < 0
      ? '−'
      : '';
  var mhz =
      '${kHz.abs() ~/ 1000}.${(kHz.abs() % 1000).toString().padLeft(3, '0')}';
  while (mhz.endsWith('0') && !mhz.endsWith('.0')) {
    mhz = mhz.substring(0, mhz.length - 1);
  }
  return '${megahertz(input)} <span class="dim">($sign$mhz)</span>';
}

String entryPage(SiteConfig site, Entry e) {
  final title = '${e.callsign ?? 'Unidentified'} ${megahertz(e.outputHz)} MHz';
  String line<T>(String name, Stated<T>? stated, String Function(T) show) {
    if (stated == null) return '';
    return '<tr><th>${esc(name)}</th><td>${esc(show(stated.value))}'
        '${stated.disputed ? ' <span class="disputed" title="Another source says otherwise: see below">sources differ</span>' : ''}'
        '</td><td class="dim">${esc(_sourceName(stated.source))}</td></tr>';
  }

  return layout(site, title, '''
<h1>${esc(title)}</h1>
${e.callsign == null ? '<p class="note">None of its sources gives its callsign, so it\'s filed by where it is (${esc(e.grid)}). If you know it, <a href="${esc(entryPath(e))}/correct">tell us</a>.</p>' : ''}
${e.callsignInferred ? '<p class="note">Its callsign is our inference, from another source\'s repeater on the same frequency in the same place.</p>' : ''}
<table class="facts">
<tr><th>Output</th><td>${megahertz(e.outputHz)} MHz</td><td></td></tr>
${line('Input', e.input, (v) => '${megahertz(v)} MHz')}
${line('Access tone', e.accessTone, describeTone)}
${line('Modes', e.modes, describeModes)}
${line('City', e.city, (v) => v)}
${line('State or region', e.region, (v) => v)}
${line('Country', e.country, (v) => v)}
${line('Status', e.status, (v) => v.name)}
${line('Run by', e.owner, (v) => v)}
${line('Coordination', e.coordination, _coordination)}
</table>
<p><a class="button" href="${esc(entryPath(e))}/correct">Suggest a correction</a></p>
<h2>Where each fact was read</h2>
<p class="dim">Every source that lists this repeater, and the pages it was read
from. We publish where and when, never what a page said.</p>
${e.sources.map(_source).join('\n')}
''');
}

String _sourceName(String source) =>
    source == communitySource ? 'a correction' : source;

String _source(SourceFacts s) {
  final facts = <String>[
    if (s.inputHz != null)
      'input ${megahertz(s.inputHz!)}${s.inputAssumed ? ' (the standard offset, assumed)' : ''}',
    if (s.accessTone != null) 'tone ${describeTone(s.accessTone!)}',
    if (s.modes != null) describeModes(s.modes!),
    if (s.location != null)
      [
        s.location!.city,
        s.location!.region,
        s.location!.country,
      ].whereType<String>().join(', '),
    if (s.status != null) s.status!.name,
    if (s.owner != null) 'run by ${s.owner}',
    if (s.coordination != null) _coordination(s.coordination!),
  ].where((f) => f.isNotEmpty);
  final pages = s.pages.map((p) {
    final how = switch (p.how) {
      EvidenceHow.fetched => '',
      EvidenceHow.copied => ' (copied by a person)',
      EvidenceHow.submitted => ' (a correction)',
    };
    return '<li><a href="${esc(p.url)}" rel="nofollow noopener">${esc(p.url)}</a>'
        '$how, ${esc(p.retrievedAt.toIso8601String().substring(0, 10))}</li>';
  });
  return '''
<section class="source">
<h3>${esc(s.source == communitySource ? 'Corrections' : s.source)}</h3>
<p>${esc(facts.join('; '))}</p>
<ul>${pages.join()}</ul>
</section>''';
}

String _coordination(Coordination c) {
  if (c.expiresOn != null) {
    final day = c.expiresOn!.toIso8601String().substring(0, 10);
    return c.expired == true ? 'lapsed $day' : 'until $day';
  }
  if (c.yearsExpired != null) {
    return 'lapsed ${c.yearsExpired} years before it was read';
  }
  return c.expired == true ? 'lapsed' : 'current';
}

/// The correction form: for [entry], or with no entry, for a repeater to
/// add. [values] and [errors] are what was sent last time, when it's shown
/// again to be put right.
String correctionPage(
  SiteConfig site, {
  Entry? entry,
  Map<String, List<String>> values = const {},
  Map<String, String> errors = const {},
}) {
  String v(String name) => esc(values[name]?.firstOrNull ?? '');
  String err(String name) => errors[name] == null
      ? ''
      : '<span class="error" id="$name-error">${esc(errors[name])}</span>';
  String now<T>(Stated<T>? stated, String Function(T) show) => stated == null
      ? '<span class="dim">We have nothing.</span>'
      : '<span class="dim">Now: ${esc(show(stated.value))}, from ${esc(_sourceName(stated.source))}.</span>';
  String field(String name, String label, String hint, {String current = ''}) =>
      '''
<div class="field${errors.containsKey(name) ? ' wrong' : ''}">
<label for="$name">$label</label>
<input id="$name" name="$name" value="${v(name)}" placeholder="${esc('e.g. $hint')}" maxlength="$maxText"${errors.containsKey(name) ? ' aria-describedby="$name-error"' : ''}>
$current ${err(name)}
</div>''';

  final checked = values['mode'] ?? const [];
  final title = entry == null
      ? 'Add a repeater'
      : 'Correct ${entry.callsign ?? 'a repeater'} ${megahertz(entry.outputHz)} MHz';
  final action = entry == null ? '/add' : '${entryPath(entry)}/correct';
  return layout(site, title, turnstile: site.turnstileSiteKey != null, '''
<h1>${esc(title)}</h1>
<p>Fill in only what's wrong or missing; leave the rest blank. What you send
becomes a public <a href="https://docs.github.com/en/pull-requests">pull request</a>
on ${site.dataRepository == null ? 'the data repository' : '<a href="${esc(site.dataUrl)}">the data repository</a>'},
which a maintainer checks before it goes in. <strong>We don't ask who you
are</strong>, and nothing here should say: no names, addresses, phone
numbers or email.</p>
${site.takingCorrections ? '' : '<p class="note">This copy of the site isn\'t sending corrections: you\'ll see what would have been proposed.</p>'}
${errors['form'] == null ? '' : '<p class="error">${esc(errors['form'])}</p>'}
${errors.isEmpty ? '' : '<p class="error">Please look at what\'s marked below.</p>'}
<form method="post" action="${esc(action)}" class="correction">
${entry == null || entry.callsign == null ? field('callsign', 'Callsign', 'W0TST') : ''}
${entry == null ? field('output', 'Output (what it transmits on), MHz', '146.940') : ''}
${field('input', 'Input, MHz, or the offset', '146.340, or -0.6', current: entry == null ? '' : now(entry.input, (v) => '${megahertz(v)} MHz'))}
${field('tone', 'Access tone', '100.0, D023, or none', current: entry == null ? '' : now(entry.accessTone, describeTone))}
<fieldset class="field${errors.containsKey('mode') ? ' wrong' : ''}"><legend>Modes</legend>
${RepeaterMode.values.map((m) => '<label class="check"><input type="checkbox" name="mode" value="${m.name}"${checked.contains(m.name) ? ' checked' : ''}> ${esc(modeName(m))}</label>').join(' ')}
${entry == null ? '' : now(entry.modes, describeModes)} ${err('mode')}
</fieldset>
${field('city', 'City', 'Des Moines', current: entry == null ? '' : now(entry.city, (v) => v))}
${field('region', 'State or region', 'IA', current: entry == null ? '' : now(entry.region, (v) => v))}
${field('country', 'Country (two letters)', 'US', current: entry == null ? '' : now(entry.country, (v) => v))}
<div class="field${errors.containsKey('status') ? ' wrong' : ''}">
<label for="status">Status</label>
<select id="status" name="status">
<option value="">No change</option>
${[RepeaterStatus.operational, RepeaterStatus.offline].map((s) => '<option value="${s.name}"${v('status') == s.name ? ' selected' : ''}>${s == RepeaterStatus.operational ? 'On the air' : 'Off the air'}</option>').join()}
</select>
${entry == null ? '' : now(entry.status, (s) => s.name)} ${err('status')}
</div>
${field('owner', 'Run by: a club, or a callsign', 'Central Iowa Repeater Club', current: entry == null ? '' : now(entry.owner, (v) => v))}
<fieldset class="field${errors.containsKey('basis') || errors.containsKey('page') ? ' wrong' : ''}"><legend>How do you know?</legend>
${Basis.values.map((b) => '<label class="check"><input type="radio" name="basis" value="${b.name}"${v('basis') == b.name ? ' checked' : ''}> ${esc(b.label)}</label>').join('<br>')}
<label for="page">The page, if a page says so</label>
<input id="page" name="page" value="${v('page')}" placeholder="https://club.example.org/repeaters">
${err('basis')} ${err('page')}
</fieldset>
<div class="field${errors.containsKey('note') ? ' wrong' : ''}">
<label for="note">Anything the reviewer should know (optional; this is public)</label>
<textarea id="note" name="note" maxlength="$maxNote" rows="4">${v('note')}</textarea>
${err('note')}
</div>
<div class="field${errors.containsKey('agree') ? ' wrong' : ''}">
<label class="check"><input type="checkbox" name="agree" value="yes"${v('agree') == 'yes' ? ' checked' : ''}>
These are facts I know, or read on a page anyone may read, and I give them under
<a href="/about#licences">CC BY 4.0</a>.</label> ${err('agree')}
</div>
<div class="hp" aria-hidden="true"><label for="website">Leave this empty</label><input id="website" name="website" tabindex="-1" autocomplete="off"></div>
${site.turnstileSiteKey == null ? '' : '<div class="cf-turnstile" data-sitekey="${esc(site.turnstileSiteKey)}"></div>'}
<p><button type="submit">Send the correction</button></p>
</form>
${site.contact == null ? '' : '<p class="dim">Rather not use the form? Write to ${esc(site.contact)}, and a maintainer will put it in for you.</p>'}
''');
}

String sentPage(SiteConfig site, {Uri? pullRequest, String? proposed}) =>
    layout(site, 'Thank you', '''
<h1>Thank you</h1>
${pullRequest != null ? '''
<p>Your correction is <a href="${esc(pullRequest)}">pull request
${esc(pullRequest.pathSegments.last)}</a>. A maintainer will look at it; once
it's merged, it shows here.</p>''' : '''
<p>This copy of the site isn't sending corrections. It would have proposed:</p>
<pre>${esc(proposed)}</pre>'''}
<p><a href="/">Back to the directory</a></p>
''');

String messagePage(SiteConfig site, String title, String message) =>
    layout(site, title, '<h1>${esc(title)}</h1>\n<p>${esc(message)}</p>');

String aboutPage(SiteConfig site, Listing listing) => layout(site, 'About', '''
<h1>About the Guide</h1>
<p>${esc(site.name)} is an open directory of amateur radio repeaters:
${listing.length} so far, from ${listing.sourceCount} sources. It's built by
reading what repeater owners, clubs and coordinators publish themselves, and
by corrections from the people who run and use them.</p>
<h2>What we read, and what we never copy</h2>
<ul>
<li>We never read a site that forbids it: its robots.txt, its terms, or its
pages. Such a site goes on a public block list, with the reason.</li>
<li>Facts, never words. We publish a callsign, a frequency, a tone, a place;
each fact carries the address of the page it was read from and when, and
nothing the page said.</li>
<li>Nothing personal: no person's name, street address, phone number or
email.</li>
<li>A source that objects is taken out, everything that came from it.</li>
</ul>
<h2>Corrections</h2>
<p>Anyone can suggest one, from a repeater's page, without an account. It
becomes a public pull request${site.dataRepository == null ? '' : ' on <a href="${esc(site.dataUrl)}">the data repository</a>'},
a maintainer checks it, and once it's merged it shows here, credited as a
correction and dated. Who sent it isn't recorded. If you use GitHub, you can
also open a pull request there yourself.</p>
<h2 id="licences">Licences</h2>
<p><strong>The data</strong> is under the
<a href="https://creativecommons.org/licenses/by/4.0/">Creative Commons
Attribution 4.0 International licence</a> (CC BY 4.0). Use it for anything,
commercially included; credit it as: <q>$credit</q>, with a link here where
you can. A correction you send is given under the same licence.</p>
<p><strong>The code</strong> that reads the web and serves this site is free
software under the <a href="https://www.gnu.org/licenses/gpl-3.0.html">GNU
General Public License, version 3 or later</a>.</p>
''');

/// The site's one stylesheet.
const styleSheet = '''
:root { --fg: #1d1d1f; --bg: #fbfbf8; --dim: #6b6b70; --line: #deded8;
  --accent: #1f5fa8; --warn: #a8431f; --soft: #f1f0ea;
  font-family: system-ui, -apple-system, "Segoe UI", sans-serif; line-height: 1.5; }
@media (prefers-color-scheme: dark) {
  :root { --fg: #ececea; --bg: #17181a; --dim: #9a9aa0; --line: #34353a;
    --accent: #7fb0ec; --warn: #ec9a7f; --soft: #222327; } }
* { box-sizing: border-box; }
body { margin: 0; color: var(--fg); background: var(--bg); }
header, main, footer { max-width: 56rem; margin: 0 auto; padding: 0 1rem; }
header { display: flex; justify-content: space-between; align-items: baseline;
  padding-top: 1rem; padding-bottom: 1rem; border-bottom: 1px solid var(--line); }
header nav a { margin-left: 1rem; }
.brand { font-weight: 700; font-size: 1.15rem; color: var(--fg); text-decoration: none; }
a { color: var(--accent); }
h1 { font-size: 1.7rem; margin: 1.5rem 0 1rem; }
h2 { font-size: 1.2rem; margin-top: 2rem; }
h3 { font-size: 1rem; margin-bottom: .25rem; }
.lede { font-size: 1.05rem; }
.dim { color: var(--dim); }
.note { background: var(--soft); padding: .6rem .8rem; border-radius: 6px; }
.search label { display: block; font-weight: 600; margin-bottom: .3rem; }
.search div { display: flex; gap: .5rem; }
input, select, textarea, button { font: inherit; color: inherit; }
input, select, textarea { padding: .45rem .6rem; border: 1px solid var(--line);
  border-radius: 6px; background: var(--bg); }
.search input { flex: 1; font-size: 1.1rem; }
button, .button { background: var(--accent); color: var(--bg); border: 0;
  border-radius: 6px; padding: .5rem 1rem; cursor: pointer; text-decoration: none;
  display: inline-block; font-weight: 600; }
table { border-collapse: collapse; width: 100%; }
th, td { text-align: left; padding: .4rem .6rem; border-bottom: 1px solid var(--line);
  vertical-align: top; }
.results td:nth-child(2), .results td:nth-child(3) { font-variant-numeric: tabular-nums; }
.facts th { width: 11rem; font-weight: 600; }
.disputed { font-size: .8rem; color: var(--warn); border: 1px solid var(--warn);
  border-radius: 4px; padding: 0 .3rem; margin-left: .4rem; }
.source { border-top: 1px solid var(--line); }
.source ul { padding-left: 1.2rem; overflow-wrap: anywhere; }
.correction .field { margin: 1rem 0; border: 0; padding: 0; }
.correction label, .correction legend { display: block; font-weight: 600; }
.correction label.check { display: inline-block; font-weight: 400; margin-right: 1rem; }
.correction input:not([type]), .correction textarea { width: 100%; max-width: 32rem; }
.correction .dim { display: block; font-size: .9rem; }
.wrong input, .wrong textarea, .wrong select { border-color: var(--warn); }
.error { color: var(--warn); display: block; }
.hp { position: absolute; left: -10000px; }
pre { background: var(--soft); padding: .8rem; overflow-x: auto; }
footer { margin-top: 3rem; padding-top: 1rem; padding-bottom: 2rem;
  border-top: 1px solid var(--line); color: var(--dim); font-size: .9rem; }
@media (max-width: 40rem) { .results th:nth-child(3), .results td:nth-child(3) { display: none; } }
''';
