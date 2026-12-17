import 'package:guide_crawler/guide_crawler.dart';
import 'package:test/test.dart';

const _club = FccClub(
  callsign: 'W0TST',
  name: 'Example Valley Amateur Radio Club, Inc.',
  city: 'Exampletown',
  state: 'OH',
);

ParsedPage _page(String body, [String url = 'https://example.net/']) =>
    ParsedPage(
      '<html><head><title>x</title></head><body>$body</body></html>',
      Uri.parse(url),
    );

/// A fetcher that answers from a table of addresses, and remembers what it
/// was asked, so that what guessing and following do is seen without a
/// network.
class _FakeFetcher extends Fetcher {
  _FakeFetcher(this.pages, {this.redirects = const {}})
    : super(
        policy: SourcePolicy(blocked: const []),
        minDelay: Duration.zero,
      );

  /// Address -> body; any other is a connection failure.
  final Map<String, String> pages;

  /// Address -> where a redirect takes it, whose page is then the answer.
  final Map<String, String> redirects;
  final asked = <String>[];

  @override
  Future<FetchOutcome> get(Uri url) async {
    asked.add('$url');
    final to = Uri.parse(redirects['$url'] ?? '$url');
    final body = pages['$to'];
    if (body == null) {
      return NotFetched(url, SkipReason.error, 'no answer');
    }
    return Fetched(
      requested: url,
      url: to,
      status: 200,
      contentType: 'text/html',
      body: body,
      fetchedAt: DateTime.utc(2026, 10, 12),
    );
  }
}

void main() {
  group('guessing an address', () {
    test('tries the callsign first, then the initials, then the name', () {
      final hosts = guessHosts(_club);
      expect(hosts.first, 'w0tst.org');
      expect(hosts.take(guessTlds.length), [
        for (final tld in guessTlds) 'w0tst.$tld',
      ]);
      // Initials of "Example Valley Amateur Radio Club": evarc.
      expect(hosts, containsAll(['evarc.org', 'evarc.radio', 'evarc.club']));
      expect(
        hosts.indexOf('evarc.org'),
        greaterThan(hosts.indexOf('w0tst.xyz')),
      );
      // The name run together, for the few it suits.
      expect(hosts, contains('examplevalleyamateurradioclub.org'));
    });

    test('has the radio and club top-level domains', () {
      expect(guessTlds, containsAll(['org', 'com', 'net', 'club', 'radio']));
    });

    test('leaves out names too long or too short to be an address', () {
      const long = FccClub(
        callsign: 'W0LNG',
        name: 'The Greater Metropolitan Area Amateur Radio Emergency Society',
      );
      expect(
        guessHosts(long).where((h) => h.split('.').first.length > 32),
        everyElement(startsWith('w0lng')),
        reason: 'only the callsign, never a name that long',
      );
      const short = FccClub(callsign: 'W0TST', name: 'The Club');
      expect(guessHosts(short).every((h) => h.startsWith('w0tst.')), isTrue);
    });

    test('are not repeated', () {
      final hosts = guessHosts(_club);
      expect(hosts.toSet().length, hosts.length);
    });
  });

  group('what shows a page is the club\'s', () {
    test('its callsign, on a page about radio', () {
      expect(
        clubEvidence(_page('Welcome to W0TST, an amateur radio club.'), _club),
        contains('callsign'),
      );
    });

    test('not its callsign on a page about something else', () {
      expect(clubEvidence(_page('Buy W0TST widgets today.'), _club), isNull);
    });

    test('not a callsign inside another word or callsign', () {
      expect(
        clubEvidence(_page('An amateur radio page: W0TSTX and XW0TST.'), _club),
        isNull,
      );
    });

    test("its name: two or more of the words that tell it from others'", () {
      expect(
        clubEvidence(
          _page('The Example Valley amateur radio club meets monthly.'),
          _club,
        ),
        contains('name'),
      );
      // One shared word is not the name.
      expect(
        clubEvidence(_page('Example amateur radio news and repeater.'), _club),
        isNull,
      );
    });

    test('not a parked domain', () {
      expect(
        clubEvidence(_page('This domain is for sale. Buy now.'), _club),
        isNull,
      );
    });
  });

  group('the guesser', () {
    final on = DateTime.utc(2026, 10, 12);

    test('reads only the addresses the DNS knows, and keeps a club that shows '
        'itself', () async {
      final fetcher = _FakeFetcher({
        'https://w0tst.com/': '<title>W0TST</title>W0TST amateur radio club',
        // Resolves, but a parked page.
        'https://w0tst.org/': 'This domain is for sale.',
      });
      final looked = <String>[];
      final guesser = ClubGuesser(
        fetchers: [fetcher],
        resolves: (host) async {
          looked.add(host);
          return host == 'w0tst.com' || host == 'w0tst.org';
        },
      );

      final found = await guesser.run([_club], on: on);

      expect(found, hasLength(1));
      expect(found.single.website, Uri.parse('https://w0tst.com/'));
      expect(found.single.found.via, 'address-guess');
      expect(found.single.found.detail, contains('w0tst.com'));
      expect(found.single.region, 'OH');
      // The parked org was read and rejected; no unresolved address was.
      expect(fetcher.asked, ['https://w0tst.org/', 'https://w0tst.com/']);
      // The DNS was asked about www. too, for names with nothing bare.
      expect(looked, contains('www.w0tst.net'));
      expect(guesser.tried, 1);
    });

    test(
      'keeps the address it tried, and notes where it forwards to',
      () async {
        final fetcher = _FakeFetcher(
          {'https://sites.example/view/w0tst': 'W0TST: an amateur radio club'},
          redirects: {
            'https://w0tst.club/': 'https://sites.example/view/w0tst',
          },
        );
        final guesser = ClubGuesser(
          fetchers: [fetcher],
          resolves: (host) async => host == 'w0tst.club',
        );

        final found = await guesser.run([_club], on: on);

        expect(found.single.website, Uri.parse('https://w0tst.club/'));
        expect(
          found.single.found.detail,
          contains('redirects to https://sites.example/view/w0tst'),
        );
      },
    );

    test('tries http where https is not there', () async {
      final fetcher = _FakeFetcher({
        'http://w0tst.org/': 'W0TST: an amateur radio club',
      });
      final guesser = ClubGuesser(
        fetchers: [fetcher],
        resolves: (host) async => host == 'w0tst.org',
      );

      final found = await guesser.run([_club], on: on);

      expect(found.single.website, Uri.parse('http://w0tst.org/'));
      expect(fetcher.asked, ['https://w0tst.org/', 'http://w0tst.org/']);
    });

    test('uses www. where the bare name has no address', () async {
      final fetcher = _FakeFetcher({
        'https://www.w0tst.org/': 'W0TST: an amateur radio club',
      });
      final guesser = ClubGuesser(
        fetchers: [fetcher],
        resolves: (host) async => host == 'www.w0tst.org',
      );

      final found = await guesser.run([_club], on: on);

      expect(found.single.website, Uri.parse('https://www.w0tst.org/'));
    });

    test('finds nothing, and reads nothing, where nothing resolves', () async {
      final fetcher = _FakeFetcher({});
      final guesser = ClubGuesser(
        fetchers: [fetcher],
        resolves: (_) async => false,
      );

      expect(await guesser.run([_club], on: on), isEmpty);
      expect(fetcher.asked, isEmpty);
      expect(guesser.tried, 1);
    });

    test('is not taken in by a service hosting the page', () async {
      final fetcher = _FakeFetcher({
        'https://w0tst.org/': 'W0TST amateur radio club',
      });
      final guesser = ClubGuesser(
        fetchers: [
          _RedirectingFetcher(
            fetcher,
            Uri.parse('https://www.facebook.com/w0tst'),
          ),
        ],
        resolves: (host) async => host == 'w0tst.org',
      );

      expect(await guesser.run([_club], on: on), isEmpty);
    });

    test('leaves the clubs it is told to, and stops at the limit', () async {
      final fetcher = _FakeFetcher({});
      final guesser = ClubGuesser(
        fetchers: [fetcher],
        resolves: (_) async => false,
      );
      const other = FccClub(callsign: 'W0TSB', name: 'Other Radio Club');
      const third = FccClub(callsign: 'W0TSC', name: 'Third Radio Club');
      final triedCalls = <String>[];

      await guesser.run(
        [_club, other, third],
        on: on,
        skip: {'W0TST'},
        limit: 1,
        onTried: triedCalls.add,
      );

      expect(triedCalls, ['W0TSB']);
    });

    test('shares the clubs between fetchers, each tried once', () async {
      final a = _FakeFetcher({});
      final b = _FakeFetcher({});
      final guesser = ClubGuesser(
        fetchers: [a, b],
        resolves: (_) async => false,
      );
      final calls = <String>[];

      await guesser.run(
        [
          for (var i = 0; i < 6; i++)
            FccClub(
              callsign: 'W0TS${String.fromCharCode(65 + i)}',
              name: 'C$i',
            ),
        ],
        on: on,
        onTried: calls.add,
      );

      expect(calls.toSet(), hasLength(6));
      expect(calls, hasLength(6));
    });

    test('caps the pages read for one club', () async {
      final fetcher = _FakeFetcher({});
      final guesser = ClubGuesser(
        fetchers: [fetcher],
        resolves: (_) async => true,
        maxFetchesPerClub: 3,
      );

      await guesser.run([_club], on: on);

      expect(fetcher.asked.length, lessThanOrEqualTo(4));
    });
  });

  group('following links', () {
    final on = DateTime.utc(2026, 10, 12);
    final fcc = {
      'W0TST': _club,
      'W0TSB': const FccClub(
        callsign: 'W0TSB',
        name: 'Other River Amateur Radio Society',
      ),
    };

    test('finds the club a link names by callsign or by name', () {
      final follower = ClubLinkFollower(
        fetcher: _FakeFetcher({}),
        fccClubs: fcc,
      );
      PageLink link(String url, String text) =>
          PageLink(Uri.parse(url), text, null);

      expect(follower.clubsFor(link('https://w0tst.org/', 'Our friends')), [
        _club,
      ], reason: 'by the callsign in the address');
      expect(
        follower.clubsFor(link('https://x.example/a', 'W0TSB - Other River')),
        [fcc['W0TSB']],
        reason: 'by the callsign in the text',
      );
      expect(
        follower.clubsFor(
          link('https://x.example/a', 'Other River Amateur Radio Society'),
        ),
        [fcc['W0TSB']],
        reason: 'by its whole name',
      );
      expect(
        follower.clubsFor(link('https://x.example/a', 'Other River')),
        isEmpty,
        reason: 'a part of a name is not the name',
      );
    });

    test('a name two clubs share names neither', () {
      final twins = {
        'W0TST': _club,
        'W0TSB': const FccClub(
          callsign: 'W0TSB',
          name: 'Example Valley Amateur Radio Club',
        ),
      };
      final follower = ClubLinkFollower(
        fetcher: _FakeFetcher({}),
        fccClubs: twins,
      );
      expect(
        follower.clubsFor(
          PageLink(Uri.parse('https://x.example/'), 'Example Valley ARC', null),
        ),
        isEmpty,
      );
      expect(
        follower.clubsFor(
          PageLink(
            Uri.parse('https://x.example/'),
            'Example Valley Amateur Radio Club',
            null,
          ),
        ),
        isEmpty,
        reason: 'two clubs have it',
      );
    });

    test(
      'reads a hub, and keeps the linked clubs that show themselves',
      () async {
        final fetcher = _FakeFetcher({
          'https://hub.example/clubs': '''
          <a href="https://w0tst.org/">Example Valley ARC</a>
          <a href="https://w0tsb.org/">W0TSB</a>
          <a href="https://www.facebook.com/w0tsb">W0TSB on Facebook</a>
          <a href="https://hub.example/other">Another page of the hub</a>''',
          'https://w0tst.org/': 'W0TST: an amateur radio club',
          // W0TSB's site is someone else's.
          'https://w0tsb.org/': 'Welcome to my gardening page.',
        });
        final follower = ClubLinkFollower(fetcher: fetcher, fccClubs: fcc);
        final saved = <Club>[];

        final found = await follower.run(
          hubs: [Uri.parse('https://hub.example/clubs')],
          on: on,
          onFound: saved.add,
        );

        expect([for (final c in found) c.callsign], ['W0TST']);
        expect(saved, hasLength(1));
        expect(found.single.found.via, 'club-link');
        expect(
          found.single.found.detail,
          contains('https://hub.example/clubs'),
        );
        expect(
          fetcher.asked,
          isNot(contains('https://www.facebook.com/w0tsb')),
        );
        expect(fetcher.asked, isNot(contains('https://hub.example/other')));
      },
    );

    test('leaves the clubs it already has', () async {
      final fetcher = _FakeFetcher({
        'https://hub.example/clubs': '<a href="https://w0tst.org/">W0TST</a>',
        'https://w0tst.org/': 'W0TST: an amateur radio club',
      });
      final follower = ClubLinkFollower(fetcher: fetcher, fccClubs: fcc);

      final found = await follower.run(
        hubs: [Uri.parse('https://hub.example/clubs')],
        on: on,
        known: {'W0TST w0tst.org'},
      );

      expect(found, isEmpty);
      expect(fetcher.asked, ['https://hub.example/clubs']);
    });

    test('says nothing of a hub that is not there, and goes on', () async {
      final fetcher = _FakeFetcher({
        'https://hub.example/b': '<a href="https://w0tst.org/">W0TST</a>',
        'https://w0tst.org/': 'W0TST: an amateur radio club',
      });
      final follower = ClubLinkFollower(fetcher: fetcher, fccClubs: fcc);

      final found = await follower.run(
        hubs: [
          Uri.parse('https://hub.example/a'),
          Uri.parse('https://hub.example/b'),
        ],
        on: on,
      );

      expect(found, hasLength(1));
    });

    test('reads a short form of a name as the name', () {
      final follower = ClubLinkFollower(
        fetcher: _FakeFetcher({}),
        fccClubs: fcc,
      );
      expect(
        follower.clubsFor(
          PageLink(
            Uri.parse('https://x.example/a'),
            'Example Valley ARC',
            null,
          ),
        ),
        [_club],
      );
      expect(
        follower.clubsFor(
          PageLink(Uri.parse('https://x.example/a'), 'Other River ARS', null),
        ),
        [fcc['W0TSB']],
      );
    });

    test('follows a link that names no club to a page that says whose it is, '
        'and a move from there, and keeps the address it was given', () async {
      // As arrlva.com links the Rappahannock Valley ARC: to an old page
      // that says the site has moved, whose new address forwards to a
      // page on a site builder.
      final fetcher = _FakeFetcher(
        {
          'https://hub.example/clubs':
              '<a href="https://www.qsl.example/evarc/">The EV club</a>',
          'https://www.qsl.example/evarc/': '''
              <div class="header_title">Example Valley Amateur Radio Club</div>
              <h1>The website has moved!</h1>
              <a href="/cdn-cgi/l/email-protection">Webmaster</a>
              <a href="http://evarc.club">http://evarc.club</a>''',
          'https://sites.example/view/evarc':
              'Example Valley amateur radio club, W0TST, meets monthly.',
        },
        redirects: {'http://evarc.club': 'https://sites.example/view/evarc'},
      );
      final follower = ClubLinkFollower(fetcher: fetcher, fccClubs: fcc);

      final found = await follower.run(
        hubs: [Uri.parse('https://hub.example/clubs')],
        on: on,
      );

      expect(found, hasLength(1));
      final club = found.single;
      expect(club.callsign, 'W0TST');
      expect(club.website, Uri.parse('http://evarc.club'));
      expect(ClubTree.siteName(club.website), 'evarc.club');
      final detail = club.found.detail!;
      expect(detail, contains('linked from https://hub.example/clubs'));
      expect(detail, contains('"The EV club"'));
      expect(detail, contains('says it has moved to http://evarc.club'));
      expect(detail, contains('redirects to https://sites.example/view/evarc'));
    });

    test('does not take a club a page only mentions for the page', () async {
      final fetcher = _FakeFetcher({
        'https://hub.example/clubs':
            '<a href="https://friends.example/links">Friends</a>',
        // Another club's links page: it names W0TST and its name, but is
        // not W0TST's.
        'https://friends.example/links': '''
            <title>Links</title><h1>Our friends</h1>
            Amateur radio clubs nearby: the Example Valley Amateur Radio
            Club, W0TST.''',
      });
      final follower = ClubLinkFollower(fetcher: fetcher, fccClubs: fcc);

      final found = await follower.run(
        hubs: [Uri.parse('https://hub.example/clubs')],
        on: on,
      );

      expect(found, isEmpty);
      expect(fetcher.asked, contains('https://friends.example/links'));
    });

    test('does not take a callsign in a heading for whose page it is', () {
      final follower = ClubLinkFollower(
        fetcher: _FakeFetcher({}),
        fccClubs: fcc,
      );
      // An awards site, with an event headed with a club's callsign.
      final page = _page(
        '<h2 class="event-title">W0TST on an island, Oct 3</h2>'
            'Amateur radio awards for islands.',
        'https://awards.example/',
      );
      expect(follower.clubsNamedBy(page), isEmpty);
      expect(
        follower.clubsNamedBy(
          _page('<h1>Example Valley ARC</h1>', 'https://x.example/'),
        ),
        [_club],
        reason: 'a whole name in a heading is',
      );
    });

    test(
      'does not read again the home page of a site it has for a club',
      () async {
        final fetcher = _FakeFetcher({
          'https://hub.example/clubs': '''
            <a href="https://kept.example/">Somebody</a>
            <a href="https://kept.example/other-club/">Somebody else</a>''',
        });
        final follower = ClubLinkFollower(fetcher: fetcher, fccClubs: fcc);

        await follower.run(
          hubs: [Uri.parse('https://hub.example/clubs')],
          on: on,
          known: {'W0TSB kept.example'},
        );

        expect(fetcher.asked, [
          'https://hub.example/clubs',
          'https://kept.example/other-club/',
        ]);
      },
    );

    test('takes a short page that says the site moved for a notice, and '
        'not a long one that mentions a move', () {
      expect(
        movedTo(
          _page(
            '<h1>We have moved!</h1><a href="/old">Old</a>'
                '<a href="https://www.facebook.com/x">Facebook</a>'
                '<a href="https://new.example/">new.example</a>',
            'https://old.example/club/',
          ),
        ),
        Uri.parse('https://new.example/'),
        reason: 'the first link off the site, not a service',
      );
      final news = 'Club news. ' * 300;
      expect(
        movedTo(
          _page(
            '$news The repeater has moved to a new site on the hill. '
            '<a href="https://other.example/">Other</a>',
          ),
        ),
        isNull,
      );
    });

    test("finds a club's links pages from its home page", () async {
      final fetcher = _FakeFetcher({
        'https://club.example/': '''
          <a href="/about">About</a> <a href="/links.html">Links</a>
          <a href="/members">Members</a> <a href="/resources">Resources</a>
          <a href="https://other.example/links">Links</a>''',
      });
      final follower = ClubLinkFollower(fetcher: fetcher, fccClubs: fcc);
      final club = Club(
        name: 'Club',
        callsign: 'W0TST',
        website: Uri.parse('https://club.example/'),
        found: Found(via: 'owner', on: on),
      );

      final hubs = await follower.hubsOf(club);

      expect(hubs, [
        Uri.parse('https://club.example/'),
        Uri.parse('https://club.example/links.html'),
        Uri.parse('https://club.example/resources'),
      ]);
    });
  });

  group('the pacer', () {
    test('spaces one host, however many ask at once', () async {
      final pacer = HostPacer();
      final times = <DateTime>[];
      const gap = Duration(milliseconds: 80);

      await Future.wait([
        for (var i = 0; i < 4; i++)
          pacer
              .take('a.example:80', gap)
              .then((_) => times.add(DateTime.now())),
      ]);

      times.sort();
      // Four turns, three gaps: late timers can squeeze two gaps together,
      // so the whole spread is what to look at.
      expect(
        times.last.difference(times.first),
        greaterThanOrEqualTo(const Duration(milliseconds: 200)),
      );
    });

    test('does not hold one host up for another', () async {
      final pacer = HostPacer();
      await pacer.take('a.example:80', const Duration(seconds: 5));
      final started = DateTime.now();
      await pacer.take('b.example:80', const Duration(seconds: 5));
      expect(
        DateTime.now().difference(started),
        lessThan(const Duration(milliseconds: 200)),
      );
    });
  });
}

/// Answers every address with the page at [to], as a redirect would.
class _RedirectingFetcher extends Fetcher {
  _RedirectingFetcher(this.inner, this.to)
    : super(
        policy: SourcePolicy(blocked: const []),
        minDelay: Duration.zero,
      );

  final _FakeFetcher inner;
  final Uri to;

  @override
  Future<FetchOutcome> get(Uri url) async {
    final outcome = await inner.get(url);
    if (outcome is! Fetched) return outcome;
    return Fetched(
      requested: url,
      url: to,
      status: 200,
      contentType: 'text/html',
      body: outcome.body,
      fetchedAt: outcome.fetchedAt,
    );
  }
}
