/// A site's robots.txt, read as RFC 9309 says, so that the crawler can ask
/// whether it may fetch a path.
///
/// **Obeyed with no way round it** (the owner, 11 Oct 2026): nothing else in
/// the crawler can override what this says. What this class doesn't decide
/// is what an unfetchable robots.txt means; that's [RobotsTxt.forStatus].
class RobotsTxt {
  RobotsTxt._(this._groups, {this.allowAll = false, this.disallowAll = false});

  final List<_Group> _groups;

  /// No restriction: there's no robots.txt.
  final bool allowAll;

  /// Everything refused: it couldn't be had, or could only be had wrongly.
  final bool disallowAll;

  /// A robots.txt that allows everything.
  factory RobotsTxt.allowEverything() => RobotsTxt._(const [], allowAll: true);

  /// A robots.txt that refuses everything.
  factory RobotsTxt.refuseEverything() =>
      RobotsTxt._(const [], disallowAll: true);

  /// What a robots.txt's absence, or failure, means (RFC 9309, section
  /// 2.3.1): **a 4xx** -- there isn't one -- puts no restriction; **a 5xx,
  /// or no answer**, means the site is to be treated as refusing everything
  /// until it answers. 429 is a request to slow down, not an answer, so it
  /// refuses too: asking again later is the way to a real one.
  /// [status] null is no answer at all.
  static RobotsTxt forStatus(int? status) {
    if (status == null || status >= 500 || status == 429) {
      return RobotsTxt.refuseEverything();
    }
    return RobotsTxt.allowEverything();
  }

  /// The robots.txt in [text], which is in a file's own words and may be
  /// mistyped, mixed-case, or full of other crawlers' groups: anything not
  /// understood is ignored, as the standard asks.
  factory RobotsTxt.parse(String text) {
    final groups = <_Group>[];
    _Group? current;
    var lastWasAgent = false;
    for (final raw in text.split(RegExp(r'\r\n|\r|\n'))) {
      final hash = raw.indexOf('#');
      final line = (hash < 0 ? raw : raw.substring(0, hash)).trim();
      final colon = line.indexOf(':');
      if (colon < 1) continue;
      final field = line.substring(0, colon).trim().toLowerCase();
      final value = line.substring(colon + 1).trim();
      switch (field) {
        case 'user-agent':
          // Consecutive user-agent lines share one group.
          if (!lastWasAgent || current == null) {
            current = _Group();
            groups.add(current);
          }
          current.agents.add(value.toLowerCase());
          lastWasAgent = true;
        case 'allow' || 'disallow':
          lastWasAgent = false;
          // A rule before any user-agent line belongs to no one.
          current?.rules.add(_Rule(allow: field == 'allow', pattern: value));
        case 'crawl-delay':
          lastWasAgent = false;
          final seconds = double.tryParse(value);
          if (seconds != null && seconds >= 0) current?.crawlDelay = seconds;
        default:
          // Sitemap, host, and anything we don't know: not rules.
          lastWasAgent = false;
      }
    }
    return RobotsTxt._(groups);
  }

  /// The group that applies to [userAgent]: the one naming it (the
  /// product token, matched without regard to case), else `*`, else none.
  _Group? _groupFor(String userAgent) {
    final token = userAgent.toLowerCase();
    _Group? star;
    _Group? best;
    var bestLength = -1;
    for (final group in _groups) {
      for (final agent in group.agents) {
        if (agent == '*') {
          star ??= group;
        } else if (agent.isNotEmpty && token.contains(agent)) {
          // The longest name that matches is the most specific.
          if (agent.length > bestLength) {
            best = group;
            bestLength = agent.length;
          }
        }
      }
    }
    return best ?? star;
  }

  /// Whether [userAgent] may fetch [path] -- the path and query of the
  /// address, `/a/b?c=d` -- by the most specific rule that matches it; where
  /// an allow and a disallow match equally, the allow (RFC 9309, 2.2.2).
  bool allows(String userAgent, String path) {
    if (disallowAll) return false;
    if (allowAll) return true;
    final group = _groupFor(userAgent);
    if (group == null) return true;
    final target = path.isEmpty ? '/' : path;
    _Rule? winner;
    var winnerLength = -1;
    for (final rule in group.rules) {
      // An empty disallow is "nothing is disallowed", and matches nothing.
      if (rule.pattern.isEmpty) continue;
      if (!rule.matches(target)) continue;
      final length = rule.pattern.length;
      if (length > winnerLength ||
          (length == winnerLength && rule.allow && !winner!.allow)) {
        winner = rule;
        winnerLength = length;
      }
    }
    return winner == null || winner.allow;
  }

  /// How long the site asks to be left between requests, if it says
  /// (`Crawl-delay`, which isn't in the standard but is honoured here).
  Duration? crawlDelay(String userAgent) {
    if (disallowAll || allowAll) return null;
    final seconds = _groupFor(userAgent)?.crawlDelay;
    if (seconds == null) return null;
    return Duration(milliseconds: (seconds * 1000).round());
  }
}

class _Group {
  final agents = <String>[];
  final rules = <_Rule>[];
  double? crawlDelay;
}

class _Rule {
  _Rule({required this.allow, required this.pattern})
    : _expression = _compile(pattern);

  final bool allow;
  final String pattern;
  final RegExp _expression;

  bool matches(String path) => _expression.hasMatch(path);

  /// `*` is any run of characters, `$` at the end is the end of the path,
  /// and the rest is literal, from the start.
  static RegExp _compile(String pattern) {
    final buffer = StringBuffer('^');
    for (var i = 0; i < pattern.length; i++) {
      final c = pattern[i];
      if (c == '*') {
        buffer.write('.*');
      } else if (c == r'$' && i == pattern.length - 1) {
        buffer.write(r'$');
      } else {
        buffer.write(RegExp.escape(c));
      }
    }
    return RegExp(buffer.toString(), dotAll: true);
  }
}
