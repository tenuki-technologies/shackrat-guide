import 'dart:async';
import 'dart:io';

import 'club_finder.dart';
import 'club_match.dart';
import 'club_site.dart';
import 'clubs.dart';
import 'fetcher.dart';

/// Whether [host] has an address in the DNS: a cheap question, asked of
/// every guess before any page is, so that a guess at an address nobody
/// has registered costs a name lookup and not a request.
Future<bool> dnsResolves(String host) async {
  try {
    final found = await InternetAddress.lookup(
      host,
    ).timeout(const Duration(seconds: 4));
    return found.isNotEmpty;
  } on Object {
    return false;
  }
}

/// A counting gate: at most [limit] things at once.
class _Gate {
  _Gate(this.limit);

  final int limit;
  int _active = 0;
  final _waiting = <Completer<void>>[];

  Future<T> run<T>(Future<T> Function() task) async {
    if (_active >= limit) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    } else {
      _active++;
    }
    try {
      return await task();
    } finally {
      if (_waiting.isNotEmpty) {
        _waiting.removeAt(0).complete();
      } else {
        _active--;
      }
    }
  }
}

/// Finds clubs' websites by guessing where they are: for each FCC club, the
/// addresses a club might use (its callsign, the initials of its name, its
/// name run together, each under the common top-level domains --
/// [guessHosts]), asking the DNS which exist and then reading each that does.
///
/// **A guess is kept only if the page shows it's the club's**
/// ([clubEvidence]): it names the callsign on a page about radio, or two
/// or more of the words of the club's name. A parked domain, or someone
/// else's site at the same name, shows neither and is dropped.
///
/// Every page is read through a [Fetcher], so the block list, robots.txt
/// and the pace apply -- several fetchers may run side by side, one club
/// each, when they share a [HostPacer] and so a host is no more asked than
/// by one.
class ClubGuesser {
  ClubGuesser({
    required this.fetchers,
    this.resolves = dnsResolves,
    this.dnsAtOnce = 48,
    this.maxFetchesPerClub = 8,
    this.tlds = guessTlds,
    this.log,
  }) : assert(fetchers.isNotEmpty),
       _dns = _Gate(dnsAtOnce);

  final List<Fetcher> fetchers;
  final Future<bool> Function(String host) resolves;

  /// How many name lookups are outstanding at most.
  final int dnsAtOnce;

  /// The most pages of guessed addresses read for one club.
  final int maxFetchesPerClub;
  final List<String> tlds;
  final void Function(String line)? log;
  final _Gate _dns;

  /// How many clubs were tried, and how many addresses were looked up.
  int tried = 0;
  int lookups = 0;

  /// Tries each club in [clubs] not in [skip] (callsigns already on the
  /// list, or already tried), at most [limit] of them, and returns the clubs
  /// found. [onFound] gets each as it's found and [onTried] each callsign
  /// once it's been tried, so a long run can be saved and resumed.
  Future<List<Club>> run(
    Iterable<FccClub> clubs, {
    required DateTime on,
    Set<String> skip = const {},
    int? limit,
    void Function(Club club)? onFound,
    void Function(String callsign)? onTried,
  }) async {
    final queue = [
      for (final club in clubs)
        if (!skip.contains(club.callsign)) club,
    ];
    final todo = (limit == null ? queue : queue.take(limit)).iterator;
    final found = <Club>[];

    Future<void> work(Fetcher fetcher) async {
      while (todo.moveNext()) {
        final club = todo.current;
        final result = await _try(fetcher, club, on);
        tried++;
        if (result != null) {
          found.add(result);
          log?.call(
            'found    ${club.callsign}  ${club.name}  ${result.website}',
          );
          onFound?.call(result);
        }
        onTried?.call(club.callsign);
        if (tried % 250 == 0) {
          log?.call(
            '... $tried tried, ${found.length} found, $lookups lookups',
          );
        }
      }
    }

    await Future.wait([for (final f in fetchers) work(f)]);
    return found;
  }

  Future<Club?> _try(Fetcher fetcher, FccClub club, DateTime on) async {
    final hosts = guessHosts(club, tlds: tlds);
    // Ask the DNS about all of them at once, `www.` too where the bare
    // name has nothing.
    final addresses = await Future.wait([
      for (final host in hosts) _address(host),
    ]);
    var fetches = 0;
    for (final address in addresses) {
      if (address == null) continue;
      if (fetches >= maxFetchesPerClub) break;
      for (final scheme in const ['https', 'http']) {
        fetches++;
        final outcome = await fetcher.get(Uri.parse('$scheme://$address/'));
        switch (outcome) {
          case Fetched():
            if (isServiceHost(outcome.url)) break;
            final site = await followMoves(fetcher, outcome);
            final evidence = site.evidenceFor(club);
            if (evidence == null) break;
            return Club(
              name: club.name,
              callsign: club.callsign,
              website: site.address,
              city: club.city,
              region: club.state,
              country: 'US',
              found: Found(
                via: 'address-guess',
                on: on,
                detail: ['tried $address', ?site.how, evidence].join('; '),
              ),
            );
          case NotFetched(:final reason):
            // A server that isn't there over https may be there over http;
            // any other answer is final for this address.
            if (reason == SkipReason.error && scheme == 'https') continue;
        }
        break;
      }
    }
    return null;
  }

  /// [host], or `www.` [host], whichever the DNS knows; null if neither.
  Future<String?> _address(String host) async {
    Future<bool> lookup(String name) => _dns.run(() {
      lookups++;
      return resolves(name);
    });
    if (await lookup(host)) return host;
    if (await lookup('www.$host')) return 'www.$host';
    return null;
  }
}
