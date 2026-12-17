# ShackRat Guide

A completely open directory of amateur repeaters. **Notes, and a
beginning of code.** Started 11 Oct 2026 from the owner's outline; what's
below the outline is what follows from it, and the questions it leaves
open. What's built is in [guide/README.md](../guide/README.md): the
repeater data model with its evidence, the published JSON file, and the
crawler's rule about where it may read -- no crawling, no site, no apps
yet.

## The idea

A repeater directory built by reading what repeater owners and clubs
publish themselves -- club websites, forums, coordinators' public pages
-- and **never from an encumbered source**: a site whose robots.txt,
terms or pages forbid copying its data or reading it by program (the
block rule, below). Repeater owners can claim their entries and keep them right. The data is free for anyone to
take.

## Deliverables (the owner's list)

1. **A website** where anyone can look a repeater up, and where **a
   repeater's owner can take ownership of its entry and correct it**.
2. **Apps for the major mobile platforms.**
3. **A crawler** that reads the web and fills the database.
4. **The data as JSON, CSV and YAML files on GitHub**, for anyone to
   download.

All in Dart, like the rest of ShackRat.

## Where things live, and under what licence

- **The brand is ShackRat's**, so the Guide's code lives in this
  monorepo, in `guide/` (since 11 Oct 2026), a top-level folder of its
  own rather than under `packages/`, so the GPL line shows in the layout.
  Its layout, and what exists so far, are in [guide/README.md](../guide/README.md).
- **The data is open source, published from a separate repository**:
  the JSON, CSV and YAML files, with their history. It's
  `tenuki-technologies/shackrat-guide-data` (made 16 Dec 2026, private
  until the owner has looked it over), and its clone is the crawler's
  working folder, `data/`, which this repository ignores. It holds what
  the crawler writes and what it reads back (`facts/`, `clubs.yaml`,
  `owner_links.yaml`, `coordinators.yaml`, `uncaptured.yaml`), and not
  its scratch: the guessing run's resume marker, and `pasted/`, a page's
  words as they came, which are never published.
- **The data is under CC BY 4.0** (the owner's decision, 11 Oct 2026,
  as "CC BY"; the version, 4.0, applied 16 Dec 2026, its text in
  `DATA-LICENSE`). Anyone may use it for anything, commercially included, in a
  proprietary product included, **provided they credit the Guide**. It's
  not share-alike (as ODbL would be) and not a dedication to the public
  domain (as CC0 would be). Why it suits: ShackRat's own app, and anyone
  else's, can use the directory without taking on obligations about
  their own code or data, while the credit keeps people coming back to
  the place where owners correct their entries. What it commits us to:
  - **The licence covers what we can license.** The facts about a
    repeater aren't anyone's to license; the compilation (selection,
    arrangement) and, in places that have them, the database right are.
    CC BY 4.0 includes database rights, so it covers those too.
  - **A copy of the licence and the attribution to ask for** go in the
    data repository, and in each published file's header, so they travel
    with copies. The credit asked for (the owner, 16 Dec 2026):
    "Repeater data from ShackRat Guide, CC BY 4.0", with a link to the
    Guide where the medium allows.
  - **Owners who correct an entry on the site** are contributing to data
    published under CC BY, so the site says so where they do it, and
    what they supply is theirs to give.
  - **The words quoted as evidence aren't ours**, so they aren't
    published. A fact's evidence in a published file is the page's
    address and the date it was read, and nothing the page said (decided
    11 Oct 2026; see "What 'no encumbered data' means").
- **The Guide's code is GPL-3.0-or-later** (the owner, 16 Dec 2026, over
  GPL-3.0-only and AGPL-3.0; its text in `LICENSE`). Not AGPL, though the
  website is a server: someone who runs a changed copy as a public site
  needn't publish their changes. ShackRat itself is
  proprietary, so the line between them has to be kept clean from the
  start: the app must never import the Guide's code, or it becomes a
  derivative work of it. A test checks it both ways
  (`guide/packages/guide_data/test/boundary_test.dart`). The app can read the Guide's *data* -- files in
  a published format -- like anyone else. Anything both need (a
  repeater's data model, say) either belongs to the Guide and the app
  reads its files, or is written twice. Keeping the Guide in its own
  packages, with nothing of ShackRat's depending on them, keeps that
  possible. The GPL being applied doesn't loosen this rule.
- The existing rule about GPL sources (docs/README.md) still applies to
  ShackRat's code; the Guide being GPL doesn't loosen it.

## Corrections, and the website (16 Dec 2026)

- **Changes to the data come as pull requests on the data repository**
  (the owner, 16 Dec 2026), from the community and from owners alike, and
  a maintainer merges them. The history then says who changed what, when
  and why, a bad change is one revert, and the rules have a place to be
  checked before anything goes in.
- **A correction is a source of its own, `community`**, beside the ones
  the crawler read: `facts/<callsign>/<MHz>/community.yaml`. Not an edit
  to a crawled file, which the next scan would overwrite, and not a host
  name, so no site can be called it and the crawler never writes it.
  Its evidence is the pull request it came in and when (`how:
  submitted`), so "every fact is traced" holds for what people tell us
  too. A later correction to the same repeater replaces what it restates
  and keeps the rest, with both pull requests as its pages. The site
  shows `community` first; whether it beats every crawled source when
  the data is compiled is for the exporter, not yet built, but that's
  the expectation.
- **No GitHub account needed** (the owner, 16 Dec 2026, over a mailbox
  first and the form later): the website has a form on each repeater's
  page, and the site opens the pull request itself, as a bot account.
  Someone who uses GitHub can open one by hand as well.
- **Nothing about the person**: the form asks no name, callsign or
  email, and the pull request says only that the form sent it. Their
  note to the reviewer goes in its description, which is public, and
  never into the data -- facts, never words. What they rest it on is
  asked (they run it, they've used it, or a page says so), and a page on
  the block list is refused there and then: "nobody copies for the
  crawler what it may not fetch" applies to a person telling us what a
  page says, too. The reviewer checks the rest (a checklist in each pull
  request), robots.txt and the page's terms included.
- **Spam** is kept out by Cloudflare Turnstile, a hidden field, and a
  limit of five an hour from one address, held in memory only. Review is
  the last guard: nothing goes in unmerged.
- **The website is a server** (the owner, 16 Dec 2026, over a static
  site), in Dart (`packages/guide_site`, `shelf`). It reads the data
  repository's facts tree into memory (about 11,000 files, a second or
  two) and again on SIGHUP after a pull. No database yet: the data
  repository is the database, and the site's only writes are pull
  requests. A database comes if the site needs state of its own, such as
  owners' accounts.
- **Not AGPL, though it's a server**: see the licences, above.

## What "no encumbered data" means in practice

- **Every fact is traced to where it was read**: the page's address
  and when it was read. An entry the crawler can't trace isn't
  published. That's what lets the data be shown to be clean, and lets a
  wrong entry be traced to its source.
- **What the page said isn't published**, only where and when. The
  words a fact was taken from are someone else's, and CC BY is ours to
  give, not theirs. The crawler may keep them for itself, to check an
  entry against its page when asked: the model holds them
  (`Evidence.excerpt`) but never writes them to a published file unless
  told to, for its own records. That store isn't built. Keeping the words
  privately is a separate matter from publishing them, and hasn't been
  looked at in law. The cost of leaving them out: a reader sees where
  and when, but not what the page said then, if it has changed since;
  an archive of the page, if one exists, shows that.
- **A block list, and a list of clubs to start from** (the owner,
  11 Oct 2026). `guide/sources/blocked.yaml` names the hosts that meet
  the block rule below, each with the reason, and the
  crawler never reads one, or a subdomain, or anything a redirect leads
  to. `guide/sources/clubs/` is where it starts: a club's name,
  callsign and website, in a file for each website (12 Oct 2026; one
  list before) -- a club may have several, none is the right one, and each
  says how it was found. It stays on a club's own site and keeps to a
  polite rate.
  - **This reverses an earlier choice**, an allow list of hosts whose
    terms had each been read, with anything unlisted refused. It was
    safer by default but meant someone reading the terms of every club
    site before it could be read, and the clubs are the whole point. The
    cost of the change: a block list can only name what we've heard of,
    so the protection against an unknown encumbered host is now where
    the crawler goes (a club's own site, never a link out to elsewhere),
    not a check on the host itself. Following links off a club's site
    would need that decided again.
  - **The clubs list is built, not typed**: from the FCC's licence
    database, which lists club stations, and a search for the clubs'
    websites, then reduced to the YAML. It keeps a club's name, callsign,
    website, and city and region, and how and when it was found -- and
    **never a street address or the name of the person who holds the
    licence**, which a club's record can carry and are a private person's.
    The importer and the search aren't built; see the open questions.
- **robots.txt is obeyed, with no way round it** (the owner, 11 Oct
  2026: "100%"). The crawler fetches a site's robots.txt before anything
  else on it, and reads only what it allows, for the user agent it
  names itself with. A site that has none (a 404)
  has put no restriction there; one that can't be reached, or answers
  with a server error, is not read until it can be: the standard's
  reading (RFC 9309) is that an unreachable robots.txt means everything
  is disallowed. A `Crawl-delay` is honoured too. The same check is made
  for every address a redirect leads to. Built: `Fetcher`, tested with
  a local server, including that a disallowed or blocked address is never
  asked for, a redirect's included.
- **The block rule** (the owner, 11 Oct 2026, widened 16 Dec 2026): **a
  site that forbids copying its data or reading it by program -- in its
  robots.txt, its terms, or a notice on its pages -- goes on the block list
  once we become aware of it**, and nothing is read from it, however it's
  reached. It's about what a site says it forbids, and not a judgement of
  who competes with the Guide. It began as a site whose terms *and*
  robots.txt both prohibit scraping; it was widened as the Guide prepared to
  be published, so that it can say plainly that it copies nothing from a
  site that forbids it (below). The
  block list names the hosts, since it must to block them, and nowhere
  else are they named: the notes, the code and the commit messages state
  the rule, not the sites. Other sources are read for **facts only** (a
  callsign, a frequency, a tone, a place; never a sentence), and
  cross-referenced against others, so no one site is the directory.
  - **robots.txt is a separate matter and always obeyed** (above), for
    every site, blocked or not; a site isn't named on the block list for
    its robots.txt alone.
  - **A site whose terms prohibit automatic access is blocked too**, even
    if its robots.txt allows the page: a terms page that says no robot,
    spider or other automatic means may access the site is as plain a
    refusal as a robots.txt. Applied on 11 Oct 2026 to a national
    organisation's club finder, whose robots.txt allowed it and whose
    terms did not; the owner's call was to block it. The rule now says so
    outright.
  - **How we become aware**: the scan notes any page that carries a
    copying notice, or links to terms, so that they can be read; they're
    in its record of what it couldn't capture (`data/uncaptured.yaml`),
    for the owner to look through.
  - **No code specific to any one site** (the owner, 11 Oct 2026): how
    pages are read -- tables, lists, the free-form ones through a local
    model -- is general, so that no site's directory is what the crawler
    is built around, and dropping a source costs nothing in code.
  - **A source that objects is removed at once**, whatever was decided
    about it: `FactsTree.removeSource`, then the published data built
    again. The website should say how to ask.
- **A source whose page says not to copy it is blocked** (the owner, 16 Dec
  2026). This reverses a decision of 11 Oct 2026, kept here because the
  docs record reversed decisions. Then, a regional repeater council's
  directory -- no robots.txt, and a notice forbidding copying, reproducing
  or publishing it without written permission, with no exception for facts
  -- was read for its facts alone, on the view that facts aren't
  copyrightable and a notice can't give rights the law doesn't, with
  safeguards (facts only, its facts in files of their own, removed at once if
  it objected) and its name kept out of the notes. The view on copyright may
  well be right, but a directory that publishes what other people have
  asked it not to can't say it respects their wishes, and that is what the
  Guide wants to be able to say. So the council went on the block list,
  and everything taken from it was removed from the facts tree: its 422
  repeaters, 32 repeaters of another source that had been matched to a
  callsign it gave, and 31 clubs whose websites had been found through links
  on its page. Every other source then read was vetted again the same day
  (`tool/check_terms.sh`), and three more forbade copying: two directories
  whose pages prohibit reproduction without permission, and one that grants
  publication only of its list in full, a condition the Guide can't keep.
  The owner blocked all three, and their facts went the same way: 993
  repeaters, 17 matched to callsigns they gave, and 101 clubs found through
  their pages. Two were kept: one whose page says only "all rights
  reserved" (with a comment in its HTML about reusing the site's own
  components, not its data), and one that read freely in October but now
  answers a program with a challenge, so its facts stand as read and can't
  be refreshed. Not done, and still worth doing: telling such a source what
  the Guide is, and asking; a coordinating council may well be glad of an
  open directory that sends owners to it, and its written permission would
  take it off the list.
  - **How a page's words reached us is in the evidence** (the owner, 12 Oct
    2026: "this can be legally important"). A fact's evidence says `how`:
    absent, the crawler fetched the page, under robots.txt and the block list;
    `copied`, a person copied it in a browser and gave it to us, and our
    program never asked the site. A copied fact also carries the SHA-256 of
    the text given, the text itself being kept (never published) with the
    crawler's records. The tool a person's copies go through is
    `ingest-table` (guide/README.md).
  - **A person copies only what our crawler could have fetched** (the owner,
    16 Dec 2026, #715: "let's get rid of tainted data"). Copying by hand is
    for a page the crawler may fetch but can't read (a table built by
    script), never a way round the block list, a robots.txt that says no, or
    a bot challenge; `ingest-table` checks the page as the crawler would and
    refuses otherwise. This reverses the rule of 12 Oct 2026, which allowed
    copying a page whose robots.txt said no. The one list ever copied (a
    coordinator's 2 m list, 255 repeaters) was a frame from a host that
    challenges programs, so its facts were removed.
  - **Vetting a source** (12 Oct 2026; `tool/check_terms.sh`, one polite
    look at a site's robots.txt, its page and any terms link, for wording about
    copying). What turns up falls in four groups. **No notice, or only a
    generic "all rights reserved"**: read. **A grant with conditions**: read,
    and keep the conditions (credit the source, which every fact does by
    its pages); a grant whose conditions the Guide can't keep (to publish the
    list only in full, say) is no grant, and the source is treated as having
    a notice against copying. **A notice against copying, or against reading
    by program**: blocked (above; until 16 Dec 2026, read for facts).
    **robots.txt closes the site, a bot challenge answers, or its
    certificate is bad**: not read, and no way round is tried. A hosted map
    whose data come through a path robots.txt closes is the last of these. The
    owner's view on a data aggregator that says "all rights reserved" and
    publishes all its data for free (12 Oct 2026): fine to use, facts being
    uncopyrightable and, if not, fair use, the more so as the data are to be
    free.
  - **Not visited yet**: the scans so far have been of other sites.
- **Offset (or input) and access tone are required** (the owner, 11 Oct
  2026): a repeater can't be used without them. What it means: each
  source's facts hold what that source states, which may be incomplete;
  the **compile step** (not built) puts the sources together and publishes
  a repeater only when it has both, from some source, so one source's gap
  can be filled by another. A repeater that doesn't is kept and reported,
  not published. The scan counts, for every run, how many repeaters it found
  have each and both. Not filled by assumption: an offset given only as `+`
  or `-`, or "standard", could be completed from the band plan, which is an
  inference and a decision for the owner. Where a list lacks them (one
  coordinator's expired list does), the next lever is its detail pages,
  which may hold them -- sometimes in the values of form fields, which isn't
  read yet.
- **Expiry of coordination is a fact** (the owner, 11 Oct 2026): a
  repeater whose coordination has lapsed is kept, with `coordination`:
  whether it has expired, for how long as the source states it (`14.67
  years`, as of the date the page was read), or the date it lapses. It
  isn't a status: an expired repeater may be on the air, or off it.
  Hedged statuses ("suspected off the air", "proposed", "de-coordinated")
  aren't turned into one either; they go to the ledger.
- **The facts tree**: what each source said is kept apart, so that all of
  it can be taken out at once.
  ```
  facts/
    w0test/
      146.940/
        club.example.org.yaml    what that source said about this repeater
        other.example.net.yaml   only what that other source said
  ```
  One file per source per repeater, at callsign / megahertz / source.
  Each holds that source's assertions and the pages (address and date)
  they came from, and nothing the page said (`SourceFacts` and
  `FactsTree`, in guide_data). The published files are compiled from
  these, and a published repeater's evidence is the pages of the sources
  that agree on each fact. If there's a claim against a source,
  `FactsTree.removeSource` deletes everything from it -- and from hosts
  under it -- and the published data is built again from what's left.
  - **What the path names is what the source called it.** A repeater is
    its callsign and output frequency *as that source gives them*. Two
    sources that disagree (a typo, a repeater that moved) make two
    files, and deciding they're one repeater, and what to publish when
    they disagree on a fact, is the compile step's, not built yet: it
    needs real data from more than one source to decide well.
  - **Taking a source out of the tree doesn't take it out of history.**
    Data already in a published repository stays in its past versions;
    if it comes to that, removing it from the history is a separate job,
    and the per-source files are what make it possible to know what to
    remove.
  - **Many small files**: one per source per repeater. Fine for git at
    the scale of tens of thousands; revisit if it isn't.
  - **Repeaters with no callsign** (the owner, 16 Oct 2026). Some
    listings give a repeater with no callsign ("Unknown", or blank):
    about 62 of artscipub's 197 Virginia rows. They were dropped, but they
    carry an output, a tone and a city. Without a callsign, though,
    nothing keeps one repeater one, and the same repeater from two
    sources would be two. So **such a repeater is first matched to one we
    know**, and filed apart only if none fits:
    ```
    facts/
      w4tst/146.940/list.example.yaml           matched: "callsignFrom" says whose
      _unidentified/fm18/146.940/list.example.yaml   no match, by square
    ```
    A known repeater fits when it's from another source that gave the
    callsign itself (never one we inferred, so a guess doesn't feed a
    guess), and:
    - it has the same output, to the hertz, in the same state;
    - it's in the same city, or in the same 4-character Maidenhead square
      with the same tone;
    - and no tone, or input given outright, disagrees.

    **One callsign is a match. Two or more is no match**, and the
    callsigns go in the ledger (`unidentified-ambiguous`). The fact says
    the callsign is ours: `callsignFrom` names the sources it came from,
    and everything else in it is what its own source said. A repeater
    its own source also lists under that callsign isn't written twice
    (`unidentified-beside-own`).
    - **The square, not the subsquare.** A listing gives a city, and a
      repeater's listed city is often only the nearest town to a hilltop
      site. A square (2° by 1°, about 100 by 70 miles here) is right for
      nearly all of them; a 6-character subsquare (about 5 by 2.5 miles)
      would be wrong for many. And within a square, coordination keeps
      repeaters on one output apart, so output, square and tone nearly
      always pick out one.
    - **Where the square comes from:** the fact's coordinates if it has
      them, or else its city in the Census Bureau's Gazetteer (public
      domain: places, and the county subdivisions that are New England's
      towns), unpacked in `tmp/gazetteer` and not kept in the repository.
      A name two places in one state share, squares apart, gives no
      square. The state, which most sources don't write on each row, is
      the fact's own, or the page's (`?state=Virginia`), or the one state
      a coordinator serves (`coordinators.yaml`), or `ingest-table
      --region`.
    - **The page's state is written into the fact** (the owner, 16 Dec
      2026), not only used to place it: a page whose address names a
      state lists that state's repeaters, so a row that gives none is in
      it. Its `location` gets the state's postal code and `US`. Only when
      every page the row was read on names the same state, and never over
      a state or another country the row gives itself. The coordinator's
      one state and `--region` still only place a row, not write to it:
      they're our reading of a source, not something its page says.
    - **Matching again.** A repeater filed by square is matched again at
      the end of each scan and ingest, and by `place-unidentified`: when
      a source read later names it, it moves under the callsign, and its
      square's file goes. A match isn't undone if a later source makes it
      ambiguous; that's for the compile step, which sees `callsignFrom`.
    - **A city written differently is still found** (the owner, 16 Dec
      2026: fix them rather than lose them). Of the 449 rows the first
      artscipub run couldn't place, most were names the Gazetteer has,
      written another way: "INT FALLS", "EXCELSOR SPRGS", "N COVENTRY",
      "De Motte" (DeMotte), "BISMARK", "Lexington" (Lexington-Fayette),
      "Boise" (Boise City). So a name is tried, in turn: with listings'
      short forms written out (Mtn, Sprgs, Hts, a leading N.); without its
      spaces; as the shorter form of a Census name (before its hyphen,
      without a last "City" or "Town"); then one edit away (a letter
      added, dropped, changed, or two swapped), only for names of seven
      letters or more, since at six "Colora" became Corona. "A/B" is each
      part, if they agree. Any way that leads to two squares leads
      nowhere, as before. A guess here only chooses a square, which is
      100 miles across; the city the source wrote stays as it wrote it.
      Tried against the real Gazetteer, 199 of the 449 rows' names are
      now found in some state (the ledger doesn't keep each row's state,
      so that's the most it can be).
    - **Then the USGS's names of features** (the owner, 16 Dec 2026):
      what was left was mostly not a town but a repeater's site, a peak, a
      butte, an island ("CABALLO MTN", "SANDIA CREST", "Mt. Greylock"), or
      a village too small to be a Census place ("BELDENVILLE"). The
      Geographic Names Information System's national file (public domain)
      has them. Only features a point can stand for are read (summits,
      ridges, islands, capes, populated places, lakes and the like), not
      streams or valleys, which run for miles. They're tried only when the
      Census knows the name no way at all, so a town stays the Census's;
      and a name two features in a state share, squares apart, gives
      nothing, as with towns (a state has many a "Buck Mountain"). A
      landform's plural is its singular: "CABALLO MTN" was first put at
      Caballo Mountain, a summit near Los Alamos, while another source
      puts the same repeater at Caballo, by the Caballo Mountains, 200
      miles south. As one name they're two squares, and so nowhere: better
      unplaced than wrong. With them, 372 of the 449 names are found in
      some state; read again (17 Dec 2026), artscipub's unplaced rows came
      down from 449 to 152. Left: Canadian
      rows, Saipan and American Samoa, and names too garbled to guess
      ("Mt Rbt Barron", "AMELIA COURTH").
    - Neither a city in the Gazetteer nor coordinates: nowhere to put it,
      and it's noted (`unidentified-unplaced`) and not written.
- **Facts aren't copyrighted, compilations can be.** A repeater's
  frequency, offset, tone and location are facts; a directory's
  selection and arrangement, and its prose, may not be free to take.
  Reading one club's page about its own repeater is a different thing
  from copying another directory's listing, even where the facts agree.
  Where this needs a lawyer's view, the docs say so.

## Open questions

- **Offsets given as a sign alone** -- **resolved 12 Oct 2026**: the owner
  said to assume the standard offset (see guide/README.md, "An offset not
  given is the band's standard offset"), marked as assumed in the facts
  (`inputAssumed`), 33 cm left alone. What follows is the reasoning at the time,
  kept: the biggest gap left (the owner:
  offset is required). After the first scan across the country, **3,292
  repeaters on three sites state only `+` or `-`**, with no size, and have
  tones but no input. The standard offsets by band would complete almost
  all of them: 29 MHz 100 kHz, 144-148 MHz 600 kHz, 222 MHz 1.6 MHz, 420-450
  MHz 5 MHz, 902 MHz 25 MHz, 1240 MHz 20 MHz, each in the direction the
  source gives; 50 MHz is 1 MHz in most places and 1.7 MHz in some, so a
  6 m offset is less safe. It is an inference, which the sign makes right for
  most and wrong for the odd coordinated exception. **Proposal**: fill it in,
  and **mark it as inferred** (`inferred: [inputHz]` on the source's facts),
  so that a source that states the size outright wins in the compile step and
  an inferred one is never shown as if it were read. Needs the owner's yes.
- **DMR color codes (and P25 NAC, NXDN RAN) as the access "tone"**: 573+ tone
  cells on the sites read say `DMR CC 3`, `CC1`: the digital access code, which
  plays the part of a tone. Not modelled; `Tone` has none, CTCSS and DCS.
  Adding a `ColorCode` (and the others) is a small change to the model and the
  published file; the ledger holds the examples until it's decided.
- **When a source first listed a repeater** (the owner, 16 Dec 2026):
  each source's file says `firstSeen`, kept when the file is written again,
  beside each page's `retrievedAt`, which says when it was last read. A
  file from before it was kept takes the earliest of its pages, so for
  those it's "no later than". A repeater filed by square and later matched
  to a callsign keeps its date. One date a file, not a list of every
  reading, which would grow every file on every scan. Per fact, below, is
  still open.
- **Last confirmed, per fact** (the owner asked for this to be looked at).
  What there is: a source's file holds its latest view, and the address and
  date of each page it was read from, rewritten on every scan, so the date on
  the pages is when the whole file was last read. What's missing is **per
  fact**: when this value was first seen, when it was last seen to hold, and
  that it has changed. **Proposal**: on each source's file, `confirmed:
  {inputHz: {since, last}, ...}` for each fact it states: `last` is set to the
  date of the page on every scan that still states the same value, `since` is
  when that value was first seen and is reset when the value changes. A fact the
  source stopped stating is dropped from the file (the file is the latest
  view); a repeater whose row has gone leaves its file as it was, its old date
  showing how stale it is. Not proposed yet: a history of past values, which
  grows the data and answers a question nobody has asked. What it buys: the
  compile step can prefer recent confirmation, a reader can see how fresh a
  fact is, and a scan can skip a page whose facts were confirmed yesterday.
  Decisions: whether `since` is wanted at all or `last` is enough, and whether
  a history of changes is worth keeping.
- **What isn't read yet, from the first scan across the country**: lists
  published as PDFs (the most common, on sites with nothing else); tone or
  offset written inside notes or a code (`oet(162.2)`); a value held in a
  form field on a detail page; pages built by script; an outside database in
  a frame; sites whose robots.txt couldn't be read (a retry is made once now).
  Each is in the ledger with counts. PDFs would be read by a program run out of
  the crawler's process, in the container; not chosen.
- **Pages that need JavaScript**: **built 12 Oct 2026**, a headless
  browser through the Dart port of Puppeteer (`puppeteer` on pub.dev,
  BSD-3, 3.26.0; the owner's suggestion 11 Oct 2026), `scan --render`. It
  runs only for a page that shows nothing to a plain fetch
  (`ParsedPage.wantsScripts`: script files and an empty table or almost no
  text, or a notice that it needs JavaScript), and only if no table on the
  plain page had rows. It makes the crawler able to read what a browser
  sees; it doesn't change what it may read. Every request the browser
  makes -- the page, its scripts, the data it loads, a redirect -- is held
  while the fetcher is asked (`Fetcher.admit`): the block list, the
  robots.txt, the host's turn, and it's counted, so rate limits count
  requests, not pages. Only the page's own site is spoken to: a request for
  anything on another site is refused (Puppeteer's request interception
  works in this port), so nothing reaches a third party and a page that
  pulls data from elsewhere stays unread; the refusals go in the ledger.
  Pictures, fonts, sound, video and style sheets are never asked for. A page
  gets 40 requests and 45 seconds. **Not covered**: WebSocket connections,
  which the interception doesn't see. **Still to do**: a Chrome in the
  container (the image is 10 MB because it has none, and the laptop is Arm,
  where a downloaded Chrome may not exist, so it will probably need the
  distribution's own Chromium); until then `--render` is for running the
  crawler outside it. **What it found**: a regional council's directory,
  whose table is built by script from a data file on the same site, gave 470
  rows (that council is now blocked, and its facts removed: above); the reader had also to learn that a `thead` the script left after
  the rows is still the header, and that `t79.7` or `DCS023` among a
  features column's codes is the access tone (319 of the 422 repeaters
  have one; the rest are open with no tone, or digital).
- **Finding the clubs.** Two halves: who the clubs are (the FCC's
  licence database), and where their websites are (nothing found yet).
  - **The FCC half, read 12 Oct 2026.** The weekly complete file for the
    amateur service is `https://data.fcc.gov/download/pub/uls/complete/l_amat.zip`
    (197 MB, rebuilt each Sunday; 729 MB unpacked), a plain download from a
    host whose robots.txt only turns away one named scraper. Its files are
    `|`-separated text: `EN.dat` (the licensee: 30 fields), `HD.dat`
    (the licence: 59 fields, `license_status` in the sixth), `AM.dat`
    (operator class, trustee). **The FCC's own record layout and terms
    weren't read**: fcc.gov answers 403 to a program, so the field
    positions below were taken from the data itself and are unverified until
    the layout PDF (`public_access_database_definitions`, "v9") is read in a
    browser and put under `docs/`.
  - **What the data says.** Of 1.70 million licence records, the
    `applicant_type_code` (24th field of `EN.dat`) is `I` for an individual
    (1,662,189), `B` for an organisation (30,736), and `R` (232, civil
    defence and emergency management), `M` (125, military and dams), `G`
    (40, federal). Joined to `HD.dat`, **11,542 organisations hold an active
    licence**, nearly all clubs, emergency groups and school clubs. The
    entity-type field is `L` on every record, and tells nothing.
  - **The privacy line.** `EN.dat` carries, for an individual, a name,
    street address, phone and email; for an organisation it can carry an
    attention line (usually a person's name), a street address and an email.
    The importer reads the organisation's name, callsign, city and state
    **and nothing else**, and never writes the rest anywhere. The
    downloaded file is kept out of the repository (`tmp/`).
  - **Joined by callsign, built 12 Oct 2026** (`find-clubs`): the
    websites coordinators link beside a repeater, joined to these records
    by the repeater's callsign (a repeater is usually the club's), then
    read. 153 clubs of the 14,032; thin, because few coordinator pages
    link their owners. The FCC bulk file has no email addresses (about 50
    stray `@` in 1.7 million records), so a club's mail domain can't be a
    second source.
  - **A list of clubs is read link by link** (`club-links`, 16 Oct
    2026). At first only a link whose text was a club's name exactly, or
    carried its callsign, was read, and only the page it led to. That
    missed a club: arrlva.com links "Rappahannock Valley
    ARC" (the FCC says "Amateur Radio Club") to qsl.net/rvarc, which is a
    page saying the site has moved to rvarc.club, which forwards to a
    Google Sites page. Now every link off a list's page is read; short
    forms (ARC, ARS, ARA, Assn) are written out before names are compared;
    the page says whose it is by a callsign or a club's name in its
    title, headings or address (not by what it mentions, so a links page
    isn't taken for every club it lists); a "this site has moved" page is
    followed to the new one; and **the address kept is the one linked or
    tried** (rvarc.club), not where it forwards (a site builder's page can
    change), with the forward in the finding's detail. Reading a linked
    page to learn whose it is is still finding a club's own site, not
    reading repeaters off someone else's, so the line above holds.
  - **No websites in it.** The FCC has none. They have to come from
    somewhere that costs nothing and may be read: the links on the
    coordinators' pages the scans already read (an owner column often links
    to a club's site), or a search. A search engine's results page generally
    can't be scraped under its terms, and the free tiers of search APIs have
    terms of their own, so which is open. A club with no website of its own
    (a Facebook page, say) has nothing to start from, and what to do about
    those is open.
- **Where the crawler keeps what pages said**, if it does: a store of
  its own, apart from the published data, and whether to keep it at all
  (see "What 'no encumbered data' means").
- **How an owner proves ownership**: the callsign on the repeater's
  licence or coordination, checked against the FCC's ULS (and other
  countries' equivalents)? An email to the licensee's address? A club
  officer for a club's repeater? Until it's decided, "I run this
  repeater" on the correction form is a claim the reviewer weighs, not
  proof, and there's no claiming an entry.
- **The bot's credentials**: for now a fine-grained token for a bot
  account, allowed only the data repository. A GitHub App would be
  better (short-lived tokens, no account to keep), and is more to set up.
- **The data repository** isn't made yet, nor its name, its README and
  `CONTRIBUTING.md` (how to open a correction by hand), a copy of
  `DATA-LICENSE`, or its own CI checking each pull request: that a file
  reads, is where it says it belongs, and names no blocked page.
- **Which countries first.** The US has the FCC's public licence data;
  coordination records vary by region and aren't all public.
- **What the crawler reads, and how**: extracting a repeater from a
  club's free-form page is the hard part. An AI model may do it, but
  **only one that runs locally, with no per-use charge** (the owner,
  11 Oct 2026: nothing that means buying tokens). That rules out hosted
  model APIs. Still open: which model and runner (an open-weights model
  under a licence that lets its output be used, run out of process as a
  local server), and whether this machine, or the one the crawl runs on,
  is fast enough: a small local model is slow, and the first crawl may be
  slow and not the weekly ones. A small model also invents things, so
  **nothing it says is believed until it's checked against the page**:
  each value it extracts must be found in the fetched text, or the fact
  is dropped. That check is what makes "traced to its page" true for
  model-extracted facts, and it's cheap to test with invented pages.
  Plain parsers for the common layouts (tables, lists) can take the easy
  pages first, leaving the model the free-form ones.
- **Where the crawler runs**: for now, on the owner's laptop, in a
  container (decided 11 Oct 2026; guide/README.md, "Running it"). Not on
  nb8k, which is a small box running the radios. A scheduled run on a
  server comes later, if at all.
- **Hosting** for the website (`Containerfile.site`, a 12 MB image), and
  how it relates to shackrat.com.
- **The ShackRat app as a reader**: its Memo and the repeater librarian
  (#54, programming repeater lists into HTs) are the obvious consumer.
- **Name and domain**: "ShackRat Guide" is the working name.
