# ShackRat Guide: instructions for agents

ShackRat Guide is an open directory of amateur radio repeaters (README.md).
docs/GUIDE.md is the source of truth for what it does and why, including
decisions that were reversed; read it before changing how sources are
chosen or read.

## Rules that aren't negotiable

- **Never read a site that forbids it.** A site on `sources/blocked.yaml`
  is never fetched, nor a subdomain of it, however it's reached. A site
  whose robots.txt, terms or pages forbid copying its data or reading it by
  program goes on that list, with its reason, once we know; tell the owner
  rather than reading it. robots.txt is always obeyed. A site that answers
  a program with a challenge is not read, and no way round is tried.
- **Nobody copies for the crawler what it may not fetch.** `ingest-table`
  only takes a table from a page the crawler could have fetched itself.
- **Facts, never words.** Nothing a page said is published; a fact's
  evidence is the page's address and when it was read.
- **No code specific to any one site.** How pages are read is general;
  what's particular to a source is data.
- **Nothing personal.** From the FCC's records, a club's name, callsign,
  city and state only: never a street address, a person's name, a phone
  number or an email address.
- **Nothing of ShackRat's.** ShackRat is proprietary and this code is
  GPL-3.0-or-later: never import or depend on ShackRat's packages
  (`boundary_test.dart` checks), and never copy its code here.
- **Code from elsewhere only with the owner's say**, and only under a
  licence compatible with GPL-3.0-or-later, its source and licence noted.
  Facts about a format may be learned anywhere; an implementation isn't
  copied without that.

## How to work here

- Every change: a GitHub issue, a branch named for it, a pull request with
  what changed, why and how it was tested. The owner reviews and merges.
  Never push to `main`.
- Docs change in the same pull request as the code: README.md for how
  it's built, docs/GUIDE.md for decisions and why.
- Before calling a change done, from each package's directory:
  `dart analyze --fatal-infos` and `dart test`, and `tool/format.sh
  --check` from the root. Add tests for the new path, its failures
  included.
- Say exactly how something was tested: against local test sites, or
  against the real web (which sites, how many requests).
- Be polite to the sites read: the fetcher's pace and robots.txt, always.
