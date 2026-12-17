import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'robots.dart';
import 'source_policy.dart';

/// What the crawler calls itself: the name robots.txt groups are matched
/// against is the part before the slash.
///
/// A site's owner who sees us in their logs should be able to find out who
/// we are and how to ask us to stop. The page is `website/public/guide.html`
/// -- **live only once the website is deployed** -- so the project's public
/// address (the one on its home page) is here as well, to reach someone
/// before then.
const String defaultUserAgent =
    'ShackRatGuide/0.1 (+https://shackrat.com/guide; hello@shackrat.com)';

/// Why an address wasn't fetched.
enum SkipReason {
  /// On the block list, or not a web address.
  blocked,

  /// The site's robots.txt says no (or couldn't be had, which counts as no).
  robots,

  /// The site answered something other than a page.
  status,

  /// It answered, but with something that isn't a web page.
  contentType,

  /// A page longer than we read.
  tooLarge,

  /// Redirected more times than we follow.
  tooManyRedirects,

  /// No answer: refused, timed out, a certificate we won't trust.
  error,
}

/// The result of asking for an address: a page, or a reason there isn't one.
sealed class FetchOutcome {
  const FetchOutcome();
}

class Fetched extends FetchOutcome {
  const Fetched({
    required this.requested,
    required this.url,
    required this.status,
    required this.contentType,
    required this.body,
    required this.fetchedAt,
  });

  /// What was asked for.
  final Uri requested;

  /// Where it was found, after any redirects: what relative links in it are
  /// relative to.
  final Uri url;

  final int status;
  final String contentType;
  final String body;

  /// UTC.
  final DateTime fetchedAt;
}

class NotFetched extends FetchOutcome {
  const NotFetched(this.url, this.reason, this.detail);

  /// The address that wasn't fetched: after a redirect, that may not be the
  /// one that was asked for.
  final Uri url;
  final SkipReason reason;

  /// In words, for a person reading a log.
  final String detail;

  @override
  String toString() => '$url: ${reason.name}: $detail';
}

/// When each host may next be asked for something, kept by whoever asks.
///
/// A host's turn is **reserved at once**, before waiting for it, so any
/// number of fetchers (or callers) sharing one pacer line up and are spaced
/// by the host's gap, and none can slip in between another's check and its
/// request. A fetcher on its own has a pacer of its own.
class HostPacer {
  final _next = <String, DateTime>{};

  /// Waits for [host]'s turn, and reserves the one after it [spacing] later.
  Future<void> take(String host, Duration spacing) async {
    final now = DateTime.now();
    final known = _next[host];
    final slot = known != null && known.isAfter(now) ? known : now;
    _next[host] = slot.add(spacing);
    final wait = slot.difference(now);
    if (wait > Duration.zero) await Future<void>.delayed(wait);
  }

  /// A request to [host] has ended: the next is at least [spacing] from
  /// now, whatever was reserved before it started.
  void finished(String host, Duration spacing) {
    final earliest = DateTime.now().add(spacing);
    final known = _next[host];
    if (known == null || known.isBefore(earliest)) _next[host] = earliest;
  }
}

/// Fetches web pages, politely, and **never where it mustn't**.
///
/// Before every request -- the first one, and each redirect it leads to --
/// it asks the block list, then reads the site's robots.txt (once, kept for
/// the life of this object) and asks that. A site whose robots.txt can't be
/// had is not read (RobotsTxt.forStatus). Requests to one host are spaced
/// by at least [minDelay], or the site's `Crawl-delay` if that's longer,
/// and one is made at a time: calls are queued, so two callers can't
/// together be less polite than one.
///
/// It reads web pages only (HTML), up to [maxBytes], and says why when it
/// doesn't. It doesn't run scripts: a page that needs them shows what it
/// shows, unless a [Renderer] is asked for it, which makes its own requests
/// through [admit] so that they're held to the same rules.
class Fetcher {
  Fetcher({
    required this.policy,
    this.userAgent = defaultUserAgent,
    this.minDelay = const Duration(seconds: 2),
    this.timeout = const Duration(seconds: 20),
    this.maxBytes = 2 * 1024 * 1024,
    this.maxRedirects = 5,
    this.retryAfter = const Duration(seconds: 5),
    HttpClient? client,
    HostPacer? pacer,
  }) : _client = client ?? HttpClient(),
       _pacer = pacer ?? HostPacer() {
    _client
      ..userAgent = userAgent
      ..autoUncompress = true
      ..connectionTimeout = timeout;
  }

  final SourcePolicy policy;
  final String userAgent;
  final Duration minDelay;
  final Duration timeout;
  final int maxBytes;
  final int maxRedirects;

  /// How long to wait before the one retry a page gets when its connection
  /// drops (a server closing on us, a socket reset). Once, and not for a
  /// timeout, a refusal or anything the site said: those are answers.
  final Duration retryAfter;
  final HttpClient _client;

  /// When each host may next be asked. Shared between fetchers that run
  /// side by side, so that however many there are, a host is no more
  /// pestered than by one.
  final HostPacer _pacer;

  /// The most of a robots.txt that's read, as the standard says.
  static const int _maxRobotsBytes = 500 * 1024;

  final _robots = <String, RobotsTxt>{};
  Future<void> _queue = Future.value();

  /// How many requests went out: pages, robots.txt files and redirects.
  int requests = 0;

  /// The name robots.txt groups are matched against.
  String get _token => userAgent.split(RegExp(r'[/\s]')).first;

  /// Asks for [url], and says what came of it.
  Future<FetchOutcome> get(Uri url) {
    final done = _queue.then((_) => _get(url));
    _queue = done.then((_) {}, onError: (Object _) {});
    return done;
  }

  /// Asks leave to make a request that something else will make (a browser
  /// loading a page's scripts): the block list, the site's robots.txt and
  /// the host's turn, exactly as for [get], and the request is counted. Null
  /// means go ahead; otherwise, why not. Queued with [get], so a browser and
  /// the scanner together are no less polite than either alone.
  Future<NotFetched?> admit(Uri url) {
    final done = _queue.then((_) => _admit(url.removeFragment()));
    _queue = done.then((_) {}, onError: (Object _) {});
    return done;
  }

  Future<NotFetched?> _admit(Uri url) async {
    final blocked = policy.refusal(url);
    if (blocked != null) return NotFetched(url, SkipReason.blocked, blocked);
    final robots = await _robotsFor(url);
    if (!robots.allows(_token, _pathOf(url))) {
      return NotFetched(
        url,
        SkipReason.robots,
        robots.disallowAll
            ? "its robots.txt couldn't be read, so nothing is"
            : 'its robots.txt disallows ${_pathOf(url)}',
      );
    }
    await _pacer.take(_hostKey(url), _spacing(robots.crawlDelay(_token)));
    requests++;
    return null;
  }

  void close() => _client.close(force: true);

  static String _hostKey(Uri url) => '${url.host.toLowerCase()}:${url.port}';

  Duration _spacing(Duration? crawlDelay) =>
      crawlDelay != null && crawlDelay > minDelay ? crawlDelay : minDelay;

  Future<FetchOutcome> _get(Uri asked) async {
    var url = asked.removeFragment();
    for (var hop = 0; hop <= maxRedirects; hop++) {
      final blocked = policy.refusal(url);
      if (blocked != null) return NotFetched(url, SkipReason.blocked, blocked);

      final robots = await _robotsFor(url);
      if (!robots.allows(_token, _pathOf(url))) {
        return NotFetched(
          url,
          SkipReason.robots,
          robots.disallowAll
              ? "its robots.txt couldn't be read, so nothing is"
              : 'its robots.txt disallows ${_pathOf(url)}',
        );
      }

      final _Raw raw;
      try {
        raw = await _requestOnce(url, robots.crawlDelay(_token), maxBytes);
      } on Object catch (e) {
        return NotFetched(url, SkipReason.error, _describe(e));
      }

      if (raw.location != null) {
        final next = url.resolve(raw.location!).removeFragment();
        url = next;
        continue;
      }
      if (raw.status < 200 || raw.status > 299) {
        return NotFetched(url, SkipReason.status, 'HTTP ${raw.status}');
      }
      final type = raw.contentType.split(';').first.trim().toLowerCase();
      if (type != 'text/html' && type != 'application/xhtml+xml') {
        return NotFetched(url, SkipReason.contentType, raw.contentType);
      }
      final bytes = raw.bytes;
      if (bytes == null) {
        return NotFetched(url, SkipReason.tooLarge, 'over $maxBytes bytes');
      }
      return Fetched(
        requested: asked,
        url: url,
        status: raw.status,
        contentType: raw.contentType,
        body: _decode(bytes, raw.contentType),
        fetchedAt: DateTime.now().toUtc(),
      );
    }
    return NotFetched(
      url,
      SkipReason.tooManyRedirects,
      'more than $maxRedirects redirects',
    );
  }

  /// [url]'s site's robots.txt, fetched the first time and kept.
  Future<RobotsTxt> _robotsFor(Uri url) async {
    final origin = _originOf(url);
    final known = _robots[origin];
    if (known != null) return known;
    // Built from its parts: `replace(query: '')` leaves a stray `?`, which
    // is another address as far as a server is concerned.
    final robots = await _fetchRobots(
      Uri(
        scheme: url.scheme,
        host: url.host,
        port: url.hasPort ? url.port : null,
        path: '/robots.txt',
      ),
    );
    return _robots[origin] = robots;
  }

  Future<RobotsTxt> _fetchRobots(Uri start) async {
    var url = start;
    for (var hop = 0; hop <= maxRedirects; hop++) {
      // Even here: a robots.txt that redirects to a blocked host isn't read.
      if (policy.refusal(url) != null) return RobotsTxt.refuseEverything();
      final _Raw raw;
      try {
        raw = await _requestOnce(url, null, _maxRobotsBytes, any: true);
      } on Object {
        return RobotsTxt.forStatus(null);
      }
      if (raw.location != null) {
        url = url.resolve(raw.location!).removeFragment();
        continue;
      }
      if (raw.status >= 200 && raw.status < 300) {
        // Longer than the standard reads: the rest is dropped.
        final bytes = raw.bytes ?? const <int>[];
        return RobotsTxt.parse(utf8.decode(bytes, allowMalformed: true));
      }
      return RobotsTxt.forStatus(raw.status);
    }
    return RobotsTxt.forStatus(null);
  }

  /// [_request], and once more after [retryAfter] if the connection dropped:
  /// an [HttpException] or [SocketException] (not a timeout, which is a
  /// site that's slow, and not an HTTP status, which is an answer).
  Future<_Raw> _requestOnce(
    Uri url,
    Duration? crawlDelay,
    int limit, {
    bool any = false,
  }) async {
    try {
      return await _request(url, crawlDelay, limit, any: any);
    } on HttpException {
      // fall through to the retry
    } on SocketException {
      // fall through to the retry
    }
    await Future<void>.delayed(retryAfter);
    return _request(url, crawlDelay, limit, any: any);
  }

  /// One request, after waiting for the host's turn. Doesn't follow
  /// redirects: [location] says where one points. With [any], the body is
  /// read whatever its type; and past [limit] bytes, [_Raw.bytes] is null for
  /// a page but kept to the limit for a robots.txt (see [_readLimited]).
  Future<_Raw> _request(
    Uri url,
    Duration? crawlDelay,
    int limit, {
    bool any = false,
  }) async {
    final host = _hostKey(url);
    final spacing = _spacing(crawlDelay);
    await _pacer.take(host, spacing);
    requests++;
    try {
      final request = await _client.getUrl(url).timeout(timeout);
      request.followRedirects = false;
      request.headers.set(
        HttpHeaders.acceptHeader,
        'text/html,application/xhtml+xml;q=0.9,text/plain;q=0.5',
      );
      final response = await request.close().timeout(timeout);
      final status = response.statusCode;
      final location = response.isRedirect || _isRedirect(status)
          ? response.headers.value(HttpHeaders.locationHeader)
          : null;
      final type = response.headers.contentType?.toString() ?? '';
      List<int>? bytes;
      if (location != null || status < 200 || status > 299) {
        await response.drain<void>().timeout(timeout);
      } else if (any || _readable(type)) {
        bytes = await _readLimited(response, limit, keepPartial: any);
      } else {
        await response.drain<void>().timeout(timeout);
      }
      return _Raw(status, location, type, bytes);
    } finally {
      _pacer.finished(host, spacing);
    }
  }

  static bool _isRedirect(int status) =>
      status == 301 ||
      status == 302 ||
      status == 303 ||
      status == 307 ||
      status == 308;

  static bool _readable(String contentType) {
    final type = contentType.split(';').first.trim().toLowerCase();
    return type == 'text/html' || type == 'application/xhtml+xml';
  }

  /// The body, or null if it's longer than [limit] (and then it stops
  /// reading). With [keepPartial], what was read up to [limit] instead.
  Future<List<int>?> _readLimited(
    HttpClientResponse response,
    int limit, {
    required bool keepPartial,
  }) async {
    final bytes = <int>[];
    await for (final chunk in response.timeout(timeout)) {
      bytes.addAll(chunk);
      if (bytes.length > limit) {
        return keepPartial ? bytes.sublist(0, limit) : null;
      }
    }
    return bytes;
  }

  static String _pathOf(Uri url) {
    final path = url.path.isEmpty ? '/' : url.path;
    return url.hasQuery ? '$path?${url.query}' : path;
  }

  static String _originOf(Uri url) =>
      '${url.scheme}://${url.host.toLowerCase()}:${url.port}';

  static String _describe(Object error) => switch (error) {
    TimeoutException() => 'no answer in time',
    HandshakeException() || TlsException() => "a certificate we won't trust",
    SocketException(:final message) => message,
    HttpException(:final message) => message,
    _ => '$error',
  };

  /// The body as text: in the charset the header names if it's Latin-1,
  /// otherwise UTF-8, with anything that isn't dropped to a replacement
  /// character.
  static String _decode(List<int> bytes, String contentType) {
    final charset = RegExp(
      r'charset=([^\s;]+)',
      caseSensitive: false,
    ).firstMatch(contentType)?.group(1)?.replaceAll('"', '').toLowerCase();
    if (charset == 'iso-8859-1' ||
        charset == 'latin1' ||
        charset == 'windows-1252') {
      return latin1.decode(bytes, allowInvalid: true);
    }
    return utf8.decode(bytes, allowMalformed: true);
  }
}

class _Raw {
  const _Raw(this.status, this.location, this.contentType, this.bytes);

  final int status;
  final String? location;
  final String contentType;
  final List<int>? bytes;
}
