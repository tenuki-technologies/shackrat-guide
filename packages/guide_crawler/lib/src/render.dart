import 'dart:async';
import 'dart:io';

import 'package:puppeteer/puppeteer.dart' as pptr;

import 'fetcher.dart';
import 'page.dart';

/// Reads a page as a browser shows it, scripts run, for a page whose
/// content a plain fetch doesn't get.
///
/// It makes the crawler able to see what a browser sees; **it doesn't change
/// what it may read.** Every request the browser makes -- the page, a
/// redirect, a script, the data a script loads -- is held while the
/// [Fetcher] is asked ([Fetcher.admit]): the block list, the site's
/// robots.txt, the host's turn, and the request is counted. Beyond that:
///
/// - Only the page's own site is spoken to. A script, frame or data request
///   to another site is refused, so nothing is sent to a third party and a
///   page that pulls its content from elsewhere stays unread. (A page may
///   be redirected to another site, as a plain fetch may; what comes of
///   that is then that site's, and its requests are held to the same.)
/// - Pictures, fonts, sound, video and style sheets are never asked for:
///   they add requests and nothing to read.
/// - Anything not `http(s)` is refused, apart from `data:`, `blob:` and
///   `about:`, which go nowhere.
/// - A page makes at most [maxRequests], and takes at most [timeout].
///
/// Not covered, because the browser's request interception doesn't see
/// them: WebSocket connections. A page that opens one to another site would
/// get through; none of the pages this is for needs one, and it sends
/// nothing of ours.
///
/// One browser is started on first use and kept for the scan; [close] ends
/// it. Each page gets a tab of its own, with nothing shared between them.
class Renderer {
  Renderer({
    required this.fetcher,
    this.executablePath,
    this.timeout = const Duration(seconds: 45),
    this.maxRequests = 40,
    this.settle = const Duration(milliseconds: 500),
  });

  final Fetcher fetcher;

  /// The browser to run: Chrome or Chromium. Null looks in the usual places
  /// ([findBrowser]).
  final String? executablePath;
  final Duration timeout;
  final int maxRequests;

  /// How long to wait, once the page has stopped asking for things, for its
  /// scripts to finish with what they were given.
  final Duration settle;

  pptr.Browser? _browser;

  /// How many pages were rendered.
  int pages = 0;

  /// What the last page asked for and wasn't let have, other than the page
  /// itself: a page that shows nothing is often one whose data was refused,
  /// and this is how to tell.
  List<NotFetched> lastRefusals = const [];

  /// Renders [asked], and says what it showed: the page as the browser holds
  /// it at the end, or why there isn't one.
  Future<FetchOutcome> render(Uri asked) async {
    final start = asked.removeFragment();
    final PageSession session;
    try {
      session = await _open(start);
    } on Object catch (e) {
      return NotFetched(start, SkipReason.error, 'no browser: $e');
    }
    try {
      return await session.run().timeout(timeout);
    } on TimeoutException {
      return session.refusal ??
          NotFetched(start, SkipReason.error, 'no answer in time');
    } on Object catch (e) {
      // A navigation that was refused ends in an error from the browser:
      // what was refused is the better thing to say.
      if (session.refusal != null) return session.refusal!;
      // What the browser says of a page that answered with an error status
      // and nothing to show.
      if ('$e'.contains('ERR_HTTP_RESPONSE_CODE_FAILURE')) {
        return NotFetched(start, SkipReason.status, 'an error status');
      }
      return NotFetched(start, SkipReason.error, '$e');
    } finally {
      lastRefusals = List.of(session.subrefusals);
      await session.close();
    }
  }

  Future<PageSession> _open(Uri start) async {
    final browser = _browser ??= await pptr.puppeteer.launch(
      executablePath: executablePath ?? findBrowser(),
      headless: true,
      // Containers run as root, where Chrome won't start with its sandbox.
      noSandboxFlag: Platform.isLinux && _isRoot,
    );
    final page = await browser.newPage();
    final session = PageSession._(this, page, start);
    await session._prepare();
    return session;
  }

  static bool get _isRoot =>
      Platform.isLinux && (Platform.environment['USER'] ?? '') == 'root';

  Future<void> close() async {
    final browser = _browser;
    _browser = null;
    if (browser != null) await browser.close();
  }

  /// A browser to use, if one is installed: `CHROME_PATH`, then the usual
  /// places for Chrome, Chromium and Edge (which is Chromium), or null.
  static String? findBrowser() {
    final env = Platform.environment['CHROME_PATH'];
    final candidates = [
      if (env != null && env.isNotEmpty) env,
      if (Platform.isWindows) ...[
        for (final base in [
          Platform.environment['PROGRAMFILES'],
          Platform.environment['PROGRAMFILES(X86)'],
          Platform.environment['LOCALAPPDATA'],
        ])
          if (base != null) ...[
            '$base\\Google\\Chrome\\Application\\chrome.exe',
            '$base\\Microsoft\\Edge\\Application\\msedge.exe',
          ],
      ],
      if (Platform.isMacOS) ...[
        '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
        '/Applications/Chromium.app/Contents/MacOS/Chromium',
      ],
      if (Platform.isLinux) ...[
        '/usr/bin/chromium',
        '/usr/bin/chromium-browser',
        '/usr/bin/google-chrome',
        '/usr/bin/google-chrome-stable',
      ],
    ];
    for (final path in candidates) {
      if (File(path).existsSync()) return path;
    }
    return null;
  }
}

/// One page's visit: its tab, the rule applied to each request it makes,
/// and the first thing refused.
class PageSession {
  PageSession._(this._renderer, this._page, this._start)
    : _documentSite = siteOf(_start);

  final Renderer _renderer;
  final pptr.Page _page;
  final Uri _start;

  /// The site the document is on, which is the only one its parts may come
  /// from: the start's, and moved by a redirect.
  String _documentSite;
  int _requests = 0;

  /// The first request that was refused, and why: what to say if the page
  /// can't be had because of it.
  NotFetched? refusal;

  Future<void> _prepare() async {
    await _page.setUserAgent(_renderer.fetcher.userAgent);
    await _page.setRequestInterception(true);
    _page.onRequest.listen((request) => unawaited(_decide(request)));
  }

  static const _notFetched = {
    pptr.ResourceType.image,
    pptr.ResourceType.media,
    pptr.ResourceType.font,
    pptr.ResourceType.stylesheet,
  };

  Future<void> _decide(pptr.Request request) async {
    try {
      // Nothing to read in these: never asked for, and not worth a note.
      final verdict = _notFetched.contains(request.resourceType)
          ? NotFetched(_start, SkipReason.blocked, 'nothing to read')
          : await _verdict(request);
      if (verdict == null) {
        await request.continueRequest();
      } else {
        await request.abort();
      }
    } on Object {
      // The tab closed under it, or the request was already answered.
    }
  }

  /// Null to let the request go, else the reason it mustn't.
  Future<NotFetched?> _verdict(pptr.Request request) async {
    final url = Uri.tryParse(request.url);
    if (url == null) {
      return _refuse(_start, SkipReason.blocked, 'not an address');
    }
    if (const {'data', 'blob', 'about'}.contains(url.scheme)) return null;
    if (url.scheme != 'http' && url.scheme != 'https') {
      return _refuse(url, SkipReason.blocked, 'not a web address');
    }

    final document =
        request.isNavigationRequest && request.frame == _page.mainFrame;
    if (document) {
      // A redirect may lead elsewhere, as for a plain fetch; a page that
      // sends itself somewhere else by script doesn't get to.
      if (siteOf(url) != _documentSite && request.redirectChain.isEmpty) {
        return _refuse(url, SkipReason.blocked, 'sent elsewhere by script');
      }
    } else if (siteOf(url) != _documentSite) {
      return _refuse(
        url,
        SkipReason.blocked,
        'a page of $_documentSite asked ${siteOf(url)} for something',
      );
    }

    if (++_requests > _renderer.maxRequests) {
      return _refuse(
        url,
        SkipReason.tooLarge,
        'more than ${_renderer.maxRequests} requests for one page',
      );
    }
    final no = await _renderer.fetcher.admit(url);
    if (no != null) {
      return _refuse(url, no.reason, no.detail, document: document);
    }
    if (document) _documentSite = siteOf(url);
    return null;
  }

  /// What was refused that wasn't the page: a refused script or data
  /// request is worth saying only if the page then shows nothing, since
  /// that's usually why.
  final subrefusals = <NotFetched>[];

  /// Records a refusal. The page's own is what to report; any other is kept
  /// in [subrefusals].
  NotFetched _refuse(
    Uri url,
    SkipReason reason,
    String detail, {
    bool document = false,
  }) {
    final no = NotFetched(url, reason, detail);
    if (document) {
      refusal = no;
    } else {
      subrefusals.add(no);
    }
    return no;
  }

  Future<FetchOutcome> run() async {
    final response = await _page.goto(
      _start.toString(),
      wait: pptr.Until.networkIdle,
      timeout: _renderer.timeout,
    );
    if (refusal != null) return refusal!;
    final status = response.status;
    if (status < 200 || status > 299) {
      return NotFetched(_start, SkipReason.status, 'HTTP $status');
    }
    await Future<void>.delayed(_renderer.settle);
    final body = await _page.content ?? '';
    final limit = _renderer.fetcher.maxBytes * 4;
    final finalUrl = Uri.tryParse(_page.url ?? '') ?? _start;
    if (body.length > limit) {
      return NotFetched(finalUrl, SkipReason.tooLarge, 'over $limit bytes');
    }
    _renderer.pages++;
    return Fetched(
      requested: _start,
      url: finalUrl.removeFragment(),
      status: status,
      contentType: 'text/html',
      body: body,
      fetchedAt: DateTime.now().toUtc(),
    );
  }

  Future<void> close() async {
    try {
      await _page.close();
    } on Object {
      // Already gone.
    }
  }
}
