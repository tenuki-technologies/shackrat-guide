# ShackRat Guide

An open directory of amateur radio repeaters, built from what repeater
owners, clubs and coordinators publish themselves. A project of Tenuki
Technologies, LLC, who make [ShackRat](https://shackrat.com).

## What we read, and what we never copy

- **We never read a site that forbids it.** A site whose robots.txt,
  terms or pages forbid copying its data, or reading it by program, goes
  on our block list ([sources/blocked.yaml](sources/blocked.yaml), each
  entry with the reason), and nothing is read from it, however a link
  leads there. robots.txt is obeyed for every site, with no way round it,
  and a site that answers a program with a challenge isn't read either.
- **No one copies for the crawler what it may not read itself.** A table
  a person copies from a page is taken only if our crawler could have
  fetched that page.
- **Facts, never words.** A callsign, a frequency, a tone, a place. What a
  page said isn't published; each fact carries only the address of the
  page it was read from and when.
- **A source that objects is removed at once**, everything taken from it,
  and the data built again. Post an issue for the maintainers of this repository.

How the rules came about, and the decisions behind them, are in
[docs/GUIDE.md](docs/GUIDE.md). This file is how the code is laid out.

## The licence line

The Guide's code is to become GPL, and ShackRat is proprietary, so the
two never depend on each other. ShackRat may read the Guide's published
*data*, as anyone may, but never its code; and nothing here depends on
ShackRat's packages, which `packages/guide_data/test/boundary_test.dart`
checks. Until 16 Dec 2026 the Guide lived in ShackRat's own repository,
in `guide/`; it began here afresh, without that history. Issue numbers in
the docs from before then (#715, say) are ShackRat's.

## Licences

- **The code** is free software under the **GNU General Public License,
  version 3 or (at your option) any later version** (GPL-3.0-or-later),
  in [LICENSE](LICENSE). Copyright 2026 Tenuki Technologies, LLC.
- **The data** -- what the crawler and the website publish, and what
  people contribute -- is under the **Creative Commons Attribution 4.0
  International licence** (CC BY 4.0), in [DATA-LICENSE](DATA-LICENSE).
  Use it for anything, commercially included, provided you credit it:

  > Repeater data from ShackRat Guide, CC BY 4.0.

  with a link to the Guide where the medium allows. The facts themselves
  aren't anyone's to license; the licence covers the compilation, and the
  database right where there is one (docs/GUIDE.md).
- **A contribution** -- code in a pull request, or a correction to the
  data, through GitHub or the website's form -- is given under the same
  licence as what it changes: GPL-3.0-or-later for code, CC BY 4.0 for
  data.

## Layout

```
  packages/
    guide_data/      the repeater data model, and the published JSON file
    guide_crawler/   the crawler; so far its block list and its seed clubs
    guide_site/      the website: looking repeaters up, and corrections
  sources/
    blocked.yaml     hosts it never reads, each with why
    clubs/           the clubs it starts from, a file for each website each
                     has been found at (clubs/<CALLSIGN>/<host>.yaml)
```

To come, none started: `app/` (the mobile apps), CSV and YAML export, and the crawler's
fetching, politeness and extraction. Their directories are made when
there's something to put in them.

- **`guide_data`** -- `Repeater`, `Location`, `Tone` and `Evidence`, and
  `encodeDirectory` / `decodeDirectory` for the published JSON file
  (sorted by id, so the data repository's history shows real changes).
  Every fact an entry states carries its evidence: the page's address
  and when it was read. The words it was read from can be held
  (`Evidence.excerpt`) but are never written to a published file: they're
  someone else's, outside our licence. An entry with a fact that has no
  evidence (`untracedFacts`) isn't to be published. Pure Dart.
- **The facts tree** (`guide_data`, `package:guide_data/facts_tree.dart`,
  which uses `dart:io` and so is apart from the rest): `SourceFacts` is
  what one source said about one repeater, with the pages it came from,
  and `FactsTree` keeps them at `callsign/MHz/source.yaml` and can take a
  whole source out (`removeSource`, subdomains included). The published
  files are to be compiled from it; that step isn't built. See
  docs/GUIDE.md, "The facts tree".
- **`guide_crawler`** -- where it starts, and where it never goes.
  - `SourcePolicy` reads `sources/blocked.yaml`, a **block list** (the
    owner's decision, 11 Oct 2026, over an allow list): a host on it, or
    a subdomain of one, is never read; anything else may be. Matching
    ignores case and a trailing dot (`blocked.example.` is the same
    host), and every entry needs a reason: the block rule in docs/GUIDE.md.
  - `Club` and `ClubTree` read `sources/clubs/`, a file for each website
    each club has been found at (migrated from one list, 12 Oct 2026, so
    that finders can add at once and a change is one file; a club can have
    several websites, and none is *the* one): each club's name, callsign and
    website, how it was found and when, and only its city and region, never
    a street address or a person's name. This is what the crawler starts
    from.
  - `dart run guide_crawler check <url>...` asks the block list, and
    `dart run guide_crawler clubs` checks the clubs folder and says which
    clubs' websites are blocked. Neither reads the web.
  - `Fetcher` fetches web pages, and **never where it mustn't**. Before
    every request, a redirect's included, it asks the block list, then
    reads the site's robots.txt (RFC 9309: `*` and `$`, the longest rule
    wins, a 404 means no restriction, a server error or no answer means
    nothing is read) and asks that; it honours `Crawl-delay`, spaces
    requests to a host (two seconds unless told longer), makes one request
    at a time, and reads only HTML, up to 2 MB. **robots.txt is obeyed,
    with no way round it.** It runs no scripts.
  - `ParsedPage` reads a page for what's on it, by shape and never by
    whose it is: links, each with the section label it sits under; tables;
    and the structured things we can't capture yet -- links to data files,
    embedded JSON, frames, a page that builds itself with scripts, a notice
    against copying, links to terms.
  - `readRepeaterTable` turns a table with a frequency column and a
    callsign column into repeaters: frequencies in whole hertz, offsets and
    tones read strictly (a tone that isn't a standard CTCSS value is noted
    and not guessed at; **an offset that's a sign alone, "standard", or
    missing is the band's standard one**, marked as assumed: below).
    `Ledger` records,
    counted and sampled, what it couldn't place; a trustee or contact
    column is noted without a single value.
  - `dart run guide_crawler scan <seed-url>` ties them together. From a
    page of links it finds the sites that look like they coordinate
    repeaters (by what their links say, with the section each was linked
    under), visits some of them -- `--max-coordinators`, `--max-pages`, at
    `--delay` seconds between requests, or a site's own `Crawl-delay` if
    longer -- and reads the home page and the few same-site pages that look
    like repeater listings. It writes, under `--data` (`data/`, ignored
    by git): `facts/` (each site's repeaters, in the facts tree),
    `coordinators.yaml`, and **`uncaptured.yaml`, the ledger**: everything
    structured it met and couldn't capture -- a column no field fits, a PDF
    or spreadsheet of repeaters, JSON in a page, a frame, a page built by
    script, repeaters written as lines of text, a copying notice, a link to
    terms, a skipped page and why -- counted and sampled, for looking
    through. Nothing personal goes in it: a trustee or contact column is
    noted without a value, and mail links are counted and not kept.
  - **Pages that need scripts** (12 Oct 2026): `scan --render` reads a page
    that shows nothing to a plain fetch -- script files and an empty table, or
    a notice that it won't work without JavaScript -- through a headless
    Chrome, Chromium or Edge (`--browser`, `CHROME_PATH`, or found in the
    usual places) by way of the `puppeteer` package. It changes what the
    crawler can see, not what it may read: each request the browser makes is
    held until the fetcher has checked the block list, the site's robots.txt
    and its pace; only the page's own site is spoken to (a script that asks
    another for data is refused, and noted in the ledger as `render-refused`);
    pictures, fonts and style sheets aren't asked for; and a page makes at
    most 40 requests. WebSocket connections aren't seen by the browser's
    request interception, so aren't covered. Tried against local test sites
    under real Chrome (155, Windows x64) and on one regional council's
    directory, whose 470-row table is built by script from a data file on its
    own site: 435 repeaters read (422 once duplicates are joined), 319 of them
    with a tone (below). That council's page forbids copying, so it has
    since been blocked and its facts removed (docs/GUIDE.md). The
    container image doesn't have a browser, so `--render` doesn't work in it
    yet.
  - **Tones are checked against the standard lists** (the owner's, 12 Oct
    2026): the 50 CTCSS tones repeaters use (not the extended ones some radios
    offer: 159.8, 165.5, 171.3, 177.3, 183.5, 189.9, 196.6, 199.5, which were
    accepted before) and the 104 DCS codes; anything else is noted in the
    ledger and not kept. A tone written as a feature code in a features
    column -- `o t79.7 e`, `o DCS023` -- is read as the access tone; an `o`
    (open) alone says nothing of one.
  - **Finding clubs' websites** (12 Oct 2026): `scan` now keeps the website
    a coordinator's page links in a repeater's owner (or "coordinated to", or
    website) column, by callsign, in `data/owner_links.yaml`; and `find-clubs
    --fcc DIR` joins those to the FCC's active organisations (from the
    unpacked `l_amat.zip`: name, callsign, city and state only) by callsign,
    reads each site through the fetcher, and writes `data/clubs.yaml` (to be
    copied to `sources/` when it's liked), each with how it was found
    (`coordinator-link`) and whether the site names the callsign. Social
    and hosting services aren't a club's own site and are skipped. First
    run, from the 297 owner links the national scan gave: 203 are for an FCC
    club, 153 clubs found (80 of them on sites that don't name the callsign
    on the page read, so weaker), 50 not read (35 whose robots.txt couldn't
    be read). **The FCC's bulk file carries no emails**, so a club's mail
    domain, which was the second idea, isn't available. Against fakes and
    the real sites; the FCC file's layout is as the data shows it, not as the
    FCC's definitions say (docs/GUIDE.md).
  - **Guessing clubs' addresses and following lists of clubs** (12 Oct
    2026). `guess-clubs --fcc DIR` tries, for each FCC club, the addresses a
    club might use -- its callsign, the initials of its name, its name run
    together, under .org .com .net .club .radio .us .info .io .online .site
    .xyz, each bare and with `www.` -- asks the DNS which exist (cheap: a
    lookup, no request), and reads those through the fetcher, **keeping a
    guess only if the page shows it's the club's**: it names the callsign on
    a page about radio, or two or more of the words of its name. A parked
    domain, or a stranger's site at the name, shows neither. Several fetchers
    run side by side (`--workers`) sharing one `HostPacer`, so a host is no
    more asked than by one. `club-links --fcc DIR` reads pages that list clubs
    (`sources/club_hubs.txt`, `--hub`, and with `--from-clubs` the home and
    links pages of clubs already found) and keeps each club they link to that
    the FCC lists, by callsign or whole name, and whose own page shows it's
    the club's. Both write to `sources/clubs/` as they find (a site
    already there is left as it is) and `guess-clubs` keeps
    `data/guess_tried.txt` so a stopped run goes on from there. First trials
    (Windows, x64): guessing, 300 clubs, 34 found (11%; .org 19, .net 6, .com 5,
    .radio 2, .club 1), 12,901 lookups in 11 minutes at 8 workers; links,
    three pages (a club's resources page and two ARRL sections' club lists):
    38 more clubs. Whether a hit is the right club rests on the page check,
    not on the address.
  - **Lists of clubs read link by link** (16 Oct 2026). `club-links` now
    reads every link off a list's page (not a service's, nor the home page
    of a site already kept), and the page says whose it is: a callsign or
    a club's whole name in its title, headings or address, short forms
    (ARC, ARS, ARA, Assn) written out, as well as the link's own text. A
    short page saying the site has moved is followed to the new site, up
    to twice, in all three finders. **The address kept is the one linked or
    tried, not where it forwards**, and the forward and the move are in the
    finding's detail. Before this, arrlva.com's "Rappahannock Valley ARC"
    (K4TS) went unread. Against fakes in `club_guess_test.dart`, and run on
    the three hubs in `sources/club_hubs.txt`: 100 links read, 22 clubs
    new, K4TS at rvarc.club among them. One was wrong (usislands.org taken
    for W2PE's, from a callsign in an event's heading), so a callsign now
    counts only in a page's title or address, a whole name in a heading.
  - **A table somebody gives us** (12 Oct 2026): `ingest-table FILE --source
    HOST --page URL --headers "Callsign,Mode,Output,Input,PL,City"` reads a
    table copied out of a web page (tab-separated, as copying pastes it; or
    `--delimiter comma`) as repeaters, and writes their facts credited to
    the page, as a scan does, **and says so in each fact's evidence**:
    `"how":"copied"` (no `how` is a page our crawler fetched) and the SHA-256
    of the text we were given, which is kept as it came in `data/pasted/`, not
    published, so a fact ties to the copy and to nothing else. That a person
    copied it, and our program didn't ask the site, can matter, legally and
    otherwise. **Only for a page the crawler could have fetched itself**
    (#715, 16 Dec 2026): one it may fetch but can't read, such as a table a
    script builds from the site's own data. Before anything is kept,
    `ingest-table` fetches `--page` as a scan would (`ingestRefusal`), and
    refuses a page not on `--source`'s site, one the block list or robots.txt
    rules out, one that answers with an error (a bot challenge's 403 or 503),
    isn't a page, or doesn't answer, and one with a frame from another site,
    which the table may come from (that address can be given instead, and is
    checked in turn). **If our crawler couldn't fetch it, a person doesn't
    copy it for us.** Until then it was also for "a page whose robots.txt
    says no", a way round what stops the crawler; that's reversed, and what
    came in that way was removed (below). The headings are the words a page's headings would
    use, so what the table reader understands there it understands here
    (tones and frequencies strictly, the standard offset assumed); a title or
    a footer around the rows is left out (a row with no callsign was too,
    until it could be placed: below).
    New with it: `144.505 O` is an odd split (no sign, and the standard
    offset isn't assumed for it), `(Private)` and `(Closed)` are who may use
    it and not a tone, `100.0 CC:1` is the tone before a colour code, and
    `DCS:205` is a DCS code. First use: a 2 m coordination list of 296 lines
    gave 255 repeaters, 191 with a tone; seven tones were not standard values
    (127.0, 156.0, 4.0 ...) and were left out. **Those 255 were removed on 16
    Dec 2026** (#715), the only facts ever copied this way: the list was a
    frame from another host, which answers a program with a bot challenge, so
    the crawler could never have read it. The new check refuses that page.
    Nothing else had been made from them.
  - **Repeaters with no callsign** (16 Oct 2026; docs/GUIDE.md has why). A
    row with an output and no callsign isn't dropped any more. It's matched
    to a repeater another source names (`Placer`): same output and state,
    and the same city, or the same Maidenhead square and tone, with no tone
    or input that disagrees. One callsign fits: filed under it, with
    `callsignFrom` naming whose it was. None or several: filed under its
    square, `_unidentified/fm18/146.940/<source>.yaml`. The square is from
    the fact's coordinates or its city in the Census Gazetteer (global
    `--gazetteer`, default `../../tmp/gazetteer`, the repository's `tmp/`:
    the national place and county subdivision files, unpacked, from
    `www2.census.gov/geo/docs/maps-data/data/gazetteer/2025_Gazetteer/`,
    `2025_Gaz_place_national.zip` and `2025_Gaz_cousubs_national.zip`;
    the 2025 files separate columns with `|`, earlier ones with tabs, and
    both are read; and, in the same folder, the USGS's names of features,
    `DomesticNames_National.txt`, unpacked from
    `prd-tnm.s3.amazonaws.com/StagedProducts/GeographicNames/DomesticNames/DomesticNames_National_Text.zip`,
    known by its header). The state is the row's, the page
    address's (`?state=`), the coordinator's one region, or `ingest-table
    --region TX`. The page address's state is also written into a row
    that gives none (`usStateFromAddresses`, in `writeRows`; 16 Dec 2026):
    `location.region` as a postal code, and `country: US`, when all its
    pages agree. Each scan, `scan-pages` and `ingest-table` matches the
    filed ones again at its end, and `place-unidentified` does it alone.
    The pieces: `maidenhead` and the optional callsign, `grid` and
    `callsignFrom` of `SourceFacts` (guide_data), and `Gazetteer`, `Placer`
    and `writeRows`, which scans and ingests now share (guide_crawler).
    Against fakes (`placement_test.dart`, `unidentified_test.dart`), and
    run: artscipub read again (89 state pages), 3,155 of its 8,668 rows
    with no callsign: 133 matched to a callsign another source gave (spot
    checks agree on output, input and city), 2,573 filed by square, 449 with nowhere to put (mountain
    sites, "INT FALLS", Canadian rows, and "Lexington", which the Census
    calls Lexington-Fayette), 25 sharing a square and output with another
    of the source's (noted, not written). Few match because few other
    sources cover the same states yet. The first run had the county
    subdivisions read alongside the places, so a Lincoln township made
    Lincoln NE ambiguous; places now come first, and the run before that
    one's 659 unplaced came down to 449.
  - **Places written differently** (16 Dec 2026; docs/GUIDE.md has why).
    `Gazetteer.square` finds a city a listing wrote another way: short
    forms written out by `comparablePlace` (Mtn, Sprgs, Hts, Int, a
    leading N., -borough as -boro), then without spaces, then a shorter
    form of the Census name (Lexington for Lexington-Fayette, Boise for
    Boise City), then one edit away in names of seven letters or more;
    "A/B" by its parts when they agree. Anything giving two squares gives
    none. Against invented places (`placement_test.dart`), the failures
    included (two edits, a short name, a near miss of two places, parts
    that disagree, another state), and the ledger's 449 unplaced names
    against the real 2025 Gazetteer in every state: 199 are now found in
    some state. Then the USGS's features, after the Census
    (`Gazetteer.load` knows the file by its `feature_name` header; only
    point-like classes are read), with a landform's plural read as its
    singular ("Caballo Mtn" is a summit and a range, squares apart, so
    nowhere): 372 of the 449. Run: artscipub read again, 17 Dec 2026 (91
    pages, 93 requests, none refused): 8,973 repeaters; with no callsign,
    84 matched, 2,916 filed by square, 145 nowhere to put. Each square
    then checked against the final gazetteer, offline: the 7 the plural
    rule unplaces (Caballo Mtn, Black Hill UT, Mule Mountain AZ) were
    deleted by hand, making 152 unplaced, down from 449. Against invented
    features too, the failures included (a stream, a name in two squares,
    a province, a point at 0,0, and a Census town of the same name, which
    wins).
  - **`firstSeen`** (16 Dec 2026) on each source's file: when that source
    first listed the repeater. `FactsTree.write` keeps the earlier date of
    the file it replaces; `writeRows` carries it from a repeater's square
    file when it's matched to a callsign, and `SourceFacts.filed` when
    `place-unidentified` moves one. A file without one takes its earliest
    page. Tested in `facts_tree_test.dart` and `placement_test.dart`.
  - **What bounds the crawl is the seed list, not the block list**: it
    starts from the pages it's given and is kept to a few pages a site.
    Not built yet: PDFs, and the compile step.
  - **First real scan, 11 Oct 2026**: from a directory of coordinators
    (47 sites linked), three visited, three pages each at two seconds: 8
    pages in 20 requests (robots.txt and redirects included), none
    refused. Ten repeaters from one site's table, whose frequency and
    callsign shared a cell, which the first version couldn't read and a
    second now does. Another site publishes its lists as PDFs (16 links),
    another as a form: both in the ledger. Only three sites, so no more is
    claimed than that the machinery works on the real web.
  - **Second run, same day, after "offset and tone are required"**: the
    scan had stopped a hop short of one coordinator's directory, which
    carries both. It now reads each site's pages best first, from any page
    it has read rather than only the first, with a polite retry once if a
    connection drops. Two sites, 6 pages in 17 requests: 19 repeaters from
    one site -- 9 current, **8 of them with both offset and tone**, one
    with neither stated, and 10 on an expired list, each with its expiry
    kept as a fact (`coordination`: expired, 14.67 years). The expired list
    has no offset or tone to read. The offset and tone came from a cell of
    `input tone: 118.8, output tone: 118.8, RACES`, which the table reader
    now takes apart: an input tone is the access tone, zero meaning none, an
    output tone and the flags go to the ledger.
  - **Required fields.** A repeater needs its input (or offset) and its
    access tone to be of use, so the scan reports how many of those it
    found have each, and both. A source can be incomplete -- what one site
    states is what it states -- and the published directory is to hold
    only repeaters that, once every source is put together, have both
    (docs/GUIDE.md).
  - **An offset not given is the band's standard offset** (the owner,
    12 Oct 2026: `+` and `-` are the convention hams use; assume the standard
    offset where none is given). `standardOffsetHz` has it from the band plan
    as the ARRL Handbook gives it (chapter 18, Table 18.1): 10 m 100 kHz down,
    6 m 500 kHz down at 52 MHz and 1.7 MHz down at 53, 2 m 600 kHz (up at
    146.0 to 146.4 and 147.0 to 147.4, down elsewhere in 144.5 to 148),
    1.25 m 1.6 MHz down, 70 cm 5 MHz (up below 445, down above 447), 23 cm
    12 MHz down at 1282 to 1288. A sign given is believed and only the size
    assumed. **Every one is marked** (`inputAssumed: true` in the source's
    facts), so that a source that gives the input outright wins when they are
    put together and an assumed one is never shown as read. Not assumed: 33 cm
    (the Handbook's table doesn't make it clear), and a cell that was there
    but couldn't be read, which isn't "nothing said". The ledger counts them
    as `offset-assumed`.
  - **Saved as it goes, and resumable.** Each site's facts are written when
    that site is done, and the coordinators and the ledger are saved at the
    same point, so an interrupted scan has lost at most the site it was on.
    To pick it up, run it again with `--skip-fresh HOURS`: a site whose
    facts in `--data` were read within that long is skipped (the date is the
    one on the pages each fact came from). `--only SITE,SITE` visits just
    those sites, to read again the ones a fix to the reader helps. The ledger
    is for the run, not the tree, so a resumed run's ledger covers only what
    it visited.
  - **The first scan across the country, 11-12 Oct 2026**: all 47
    coordinator sites linked from the directory, up to eight pages each at two
    seconds (or a site's own delay): 218 pages in 348 requests, 12 minutes
    of requests. 3,161 repeaters from 16 sites, of which 1,037 had an offset
    or input, 482 a tone, 344 both. The other 31 sites gave no repeaters:
    three were closed to it by their robots.txt, which is as designed; several
    publish their lists as PDFs; two build their pages with scripts; a few
    put an outside database in a frame; two carry a notice against copying
    (flagged in the ledger, for reading); and about eleven showed nothing at
    all. Reading the ledger for why found real faults in the reader, now
    fixed: an "Access" column is the tone (not read before); `Rx Freq` and
    `Tx Freq` are the repeater's input and output; a column called "Input"
    holding only `+` and `-` is the offset's direction; `145.27 (-)` is a
    frequency with a sign; the pages of a frameset weren't read; a page about
    "how to coordinate a repeater" outranked the directory; sort-order
    variants of a table were read as new pages; a dropped connection cost a
    site its robots.txt for the whole run; a page that only sends the browser
    on (a `<meta refresh>`) was read as empty; and a directory's name lifted
    every page beneath it. Rereading twelve sites with the first of those
    fixes: tone coverage on them rose from 482 to 1,331 repeaters. Twelve
    that had given nothing, read again with the rest: one had a table, and the
    others hold their lists in PDFs (232 links on four of them), in an outside
    database behind a frame, or in nothing the reader can see.
    What is left is below, in docs/GUIDE.md.

## The data is somewhere else

The published data -- JSON, CSV, YAML -- lives in a repository of its own,
open to everyone, and not here. The crawler and exporters write to `data/`
(ignored by git), which is a clone of that repository,
[tenuki-technologies/shackrat-guide-data](https://github.com/tenuki-technologies/shackrat-guide-data)
(private for now). Its own `.gitignore` keeps the crawler's scratch out:
`guess_tried.txt` and `pasted/`. It's under **CC BY 4.0** (Licences,
above), credited as "Repeater data from ShackRat Guide, CC BY 4.0". It
carries the address and date of each page a fact was read from, and none
of what the page said.

To set up a working folder on another machine:

```sh
git clone https://github.com/tenuki-technologies/shackrat-guide-data data
```

## Running it

For now the crawler runs on the owner's own machines, in a container
(`Containerfile`, which podman and docker both build). The image is
just the compiled program and Dart's minimal runtime, 10 MB on Arm. The
block list, the clubs and the output folder are mounted in, not baked
in, so editing them needs no rebuild and what's written survives the
container. From the repository root, in PowerShell:

```
podman build -t shackrat-guide-crawler -f Containerfile .
podman run --rm --cgroups=disabled `
  -v "${PWD}\sources:/guide/sources:ro" `
  -v "${PWD}\data:/guide/data" `
  shackrat-guide-crawler check https://example.org/
```

On Linux or macOS, `-v "$PWD/sources:/guide/sources:ro"` and so on,
and leave out `--cgroups=disabled`, which only podman's Windows (WSL)
machine needs. Docker is the same with `docker` for `podman`.

Tried 11 Oct 2026 on the laptop under podman 6.0.2: it builds in about
13 seconds and `check` answers as it does outside the container
(refusing a blocked host), with exit 64 and a message if the sources aren't
mounted. Nothing but `check` exists to run.

**A local model**, when the crawler has one to use, is meant to run as a
second container beside this one, out of process, with no per-use charge
(docs/GUIDE.md). Not set up; which model and runner isn't decided.

## The website

`packages/guide_site` is a Dart server (`shelf`): it reads a facts tree
into memory and serves it. Run it from its directory:

```
dart run guide_site --facts ../../data/facts      # http://127.0.0.1:8080/
```

- **Looking up**: search by callsign or its start (`W0`, `KD0ABC`), by
  output frequency (`146.94`, `444`), or by words of the city, state or
  owner. A repeater's page (`/r/<callsign>/<MHz>`) shows a summary and,
  under it, every source and the pages it was read from, with dates. The
  summary takes each fact from the `community` source first (below), then
  from the source read most recently, an input it states before one it
  assumed; "sources differ" marks a fact another source gives otherwise.
  That's for reading only: compiling the published repeater is the
  exporter's, not built.
- **Corrections, without a GitHub account**: each repeater's page has a
  form, and `/add` one for a repeater we don't have. A person fills in
  only what's wrong, says how they know (they run it, they've used it, or
  a page says so -- a page on the block list is refused), and agrees to
  give it under CC BY 4.0. The site turns it into a **pull request on the
  data repository** changing one file, `facts/<callsign>/<MHz>/community.yaml`,
  whose evidence is the pull request itself (`how: submitted`). A maintainer
  reviews and merges it. Nothing about the person is asked or kept: the
  pull request is opened by the site's own GitHub account, their note goes
  in its description only (never in the data), and `@` mentions in it are
  broken so it notifies no one. Someone who uses GitHub can open the same
  pull request themselves.
- **Guards**: Cloudflare Turnstile, when its keys are set; a hidden field
  a program fills in and a person doesn't; five corrections an hour from
  one address, counted in memory only; forms up to 16 KB; a strict content
  security policy, and every value escaped.

Configuration: secrets from the environment only, the rest as options
(`--help`).

- `GUIDE_GITHUB_TOKEN` and `--repository owner/name`: where corrections
  go. Without both, a correction is shown, not sent. The token should be a
  fine-grained one, for a bot account, allowed contents and pull requests
  (read and write) on the data repository and nothing else.
- `GUIDE_TURNSTILE_SITE_KEY` and `GUIDE_TURNSTILE_SECRET`: Turnstile. The
  site warns when it sends corrections without it.
- `--contact`: an address shown for those who'd rather write.
- `--site-url`: the site's address, for links from a pull request.
- `--trust-proxy`: behind Cloudflare or another proxy, the address a
  request came from is the one it says.

It reads the data once, and again on SIGHUP: after a `git pull` in the
data repository, say. As a container (`Containerfile.site`, 12 MB):

```
podman build -t shackrat-guide-site -f Containerfile.site .
podman run -d --name guide-site -p 127.0.0.1:8080:8080 \
  -v "$PWD/data:/guide/data:ro" -v "$PWD/sources:/guide/sources:ro" \
  -e GUIDE_GITHUB_TOKEN -e GUIDE_TURNSTILE_SITE_KEY -e GUIDE_TURNSTILE_SECRET \
  shackrat-guide-site --repository owner/data --trust-proxy
podman kill --signal HUP guide-site     # read the data again
```

Tried 16 Dec 2026 on Linux under podman: built, served the 10,776
repeaters in `data/facts`, read them again on SIGHUP, and stopped at once
on SIGTERM. With podman's default networking, `localhost` on the host may
not reach it where `127.0.0.1` does. Where it's hosted isn't decided
(docs/GUIDE.md).

## Working on it

Each package is on its own; from its directory:

```
dart pub get
dart analyze --fatal-infos
dart test
dart run guide_crawler check https://example.org/   # from guide_crawler/
```

`tool/format.sh` formats them (`--check` to verify, as CI does). CI
(`.github/workflows/test.yml`) runs the format check, the analysis and the
tests of every package on every push and pull request.

Tests use invented repeaters, clubs and `example` addresses only. Nothing
in the repository is copied from a directory's listings.
