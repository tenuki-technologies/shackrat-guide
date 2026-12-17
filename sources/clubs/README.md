# The clubs the ShackRat Guide's crawler starts from

A file for each website each club has been found at:
`<CALLSIGN>/<host>.yaml`. There is **no one right website for a club**: the
ways of finding one (an owner's say, a coordinator's link, a link on another
club's page, a guess at an address that the page then bore out) each add
their own, and a club may have several. The picture of a club is all of its
files, as a repeater's is all its sources' (docs/GUIDE.md, "The facts
tree"). A finder only ever writes its own new files, so any number can run at
once, a hand edit is a file, and a change in git is one.

```yaml
name: "Example Radio Club"     # as the FCC licence has it
callsign: "W0EXA"
website: "https://club.example.org/"
city: "Exampletown"            # optional; city and region only --
region: "IN"                   #   never a street address, or the
country: "US"                  #   name of the person who holds it
notes: "Meets Thursdays"       # optional
found:
  via: "owner"                 # or "coordinator-link", "club-link",
  on: "2026-10-12"             #   "address-guess"
  detail: "..."                # optional: the page or the address tried
```

A site already there is left as it was found; a later finding of the same
site (with or without `www.`) doesn't replace the first.

`dart run guide_crawler clubs` checks the folder and says which of its
websites are on the blocked list. The finders are `find-clubs`,
`guess-clubs` and `club-links`.
