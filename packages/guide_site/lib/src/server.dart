import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:guide_crawler/guide_crawler.dart' show SourcePolicy;
import 'package:guide_data/guide_data.dart';
import 'package:shelf/shelf.dart';

import 'correction.dart';
import 'github.dart';
import 'guards.dart';
import 'listing.dart';
import 'pages.dart';

/// The website: looking repeaters up, and turning a correction into a pull
/// request on the data repository.
class Site {
  Site({
    required this.listing,
    required this.config,
    required this.policy,
    this.repository,
    this.turnstile,
    RateLimit? rateLimit,
    this.trustProxy = false,
    this.siteUrl,
    DateTime Function()? clock,
    void Function(String)? log,
  }) : rateLimit = rateLimit ?? RateLimit(),
       _clock = clock ?? DateTime.now,
       _log = log ?? ((m) => stderr.writeln(m));

  /// The directory as it is now; asked on every request, so it can be
  /// replaced while the site runs.
  final Listing Function() listing;
  final SiteConfig config;

  /// What a correction may not rest on: the crawler's own block list.
  final SourcePolicy policy;

  /// Where corrections go; null to show them and send nothing.
  final DataRepository? repository;
  final Turnstile? turnstile;
  final RateLimit rateLimit;

  /// Whether the address a request came from is the one a proxy in front
  /// says (`CF-Connecting-IP`, `X-Forwarded-For`), not the connection's.
  final bool trustProxy;

  /// The site's own address, for links to it from a pull request.
  final Uri? siteUrl;

  final DateTime Function() _clock;
  final void Function(String) _log;

  /// The longest form it reads.
  static const maxBody = 16 * 1024;

  Handler get handler =>
      const Pipeline().addMiddleware(_headers).addHandler(_route);

  static Middleware get _headers =>
      (inner) => (request) async {
        final response = await inner(request);
        return response.change(
          headers: {
            'content-security-policy':
                "default-src 'self'; "
                "script-src 'self' https://challenges.cloudflare.com; "
                "frame-src https://challenges.cloudflare.com; "
                "connect-src 'self' https://challenges.cloudflare.com; "
                "img-src 'self' data:; form-action 'self'; "
                "frame-ancestors 'none'; base-uri 'none'",
            'x-content-type-options': 'nosniff',
            'referrer-policy': 'strict-origin-when-cross-origin',
          },
        );
      };

  FutureOr<Response> _route(Request request) async {
    final segments = request.url.pathSegments.where((s) => s.isNotEmpty);
    final path = segments.toList();
    final get = request.method == 'GET' || request.method == 'HEAD';
    final post = request.method == 'POST';
    final list = listing();

    switch (path) {
      case [] when get:
        return _html(homePage(config, list));
      case ['style.css'] when get:
        return Response.ok(
          styleSheet,
          headers: {
            'content-type': 'text/css; charset=utf-8',
            'cache-control': 'public, max-age=3600',
          },
        );
      case ['robots.txt'] when get:
        return Response.ok(
          'User-agent: *\nDisallow: /add\nDisallow: /search\n'
          'Disallow: /r/*/correct\n',
          headers: {'content-type': 'text/plain; charset=utf-8'},
        );
      case ['search'] when get:
        final q = request.url.queryParameters['q'] ?? '';
        return _html(searchPage(config, q, list.search(q)));
      case ['about'] when get:
        return _html(aboutPage(config, list));
      case ['add'] when get:
        return _html(correctionPage(config));
      case ['add'] when post:
        return _correct(request, null);
      case ['r', ...final rest] when rest.isNotEmpty:
        final correct = rest.last == 'correct';
        final key = (correct ? rest.sublist(0, rest.length - 1) : rest).join(
          '/',
        );
        final entry = list[key];
        if (entry == null) return _notFound();
        if (!correct && get) return _html(entryPage(config, entry));
        if (correct && get) return _html(correctionPage(config, entry: entry));
        if (correct && post) return _correct(request, entry);
        return _notAllowed();
      case _ when !get && !post:
        return _notAllowed();
      default:
        return _notFound();
    }
  }

  Future<Response> _correct(Request request, Entry? entry) async {
    final fields = await _form(request);
    if (fields == null) {
      return _html(
        messagePage(config, 'Too long', 'That was more than a form holds.'),
        status: 413,
      );
    }
    // A form a program filled in: thanked, and dropped.
    if ((fields['website']?.firstOrNull ?? '').isNotEmpty) {
      return _html(messagePage(config, 'Thank you', 'It has been sent.'));
    }
    final address = _address(request);
    final result = readCorrection(fields, entry: entry, policy: policy);
    var errors = result.errors;
    // Counted only once it's right, so putting a form right isn't.
    if (errors.isEmpty && !rateLimit.allow(address)) {
      return _html(
        messagePage(
          config,
          'Please wait',
          'That\'s a lot of corrections from one place in a short time. '
              'Please try again in an hour.',
        ),
        status: 429,
      );
    }
    if (errors.isEmpty && turnstile != null) {
      final person = await turnstile!.passes(
        fields['cf-turnstile-response']?.firstOrNull,
        remoteIp: address,
      );
      if (!person) {
        errors = {
          'form': 'We couldn\'t confirm a person sent this. Please try again.',
        };
      }
    }
    if (errors.isNotEmpty) {
      return _html(
        correctionPage(config, entry: entry, values: fields, errors: errors),
        status: 400,
      );
    }

    final correction = result.correction!;
    final now = _clock().toUtc();
    SourceFacts facts(SourceFacts? existing, Uri pr) => correction.apply(
      existing,
      Evidence(url: pr, retrievedAt: now, how: EvidenceHow.submitted),
    );

    final repository = this.repository;
    if (repository == null) {
      final shown = facts(
        null,
        Uri.parse('https://github.com/example/data/pull/0'),
      );
      return _html(sentPage(config, proposed: shown.toYaml()));
    }
    final relativePath = facts(
      null,
      Uri.parse('https://example.org/'),
    ).relativePath;
    final name = relativePath
        .substring(0, relativePath.lastIndexOf('/'))
        .replaceAll('/', '-');
    final stamp = now.toIso8601String().replaceAll(RegExp(r'[^0-9]'), '');
    try {
      final opened = await repository.propose(
        relativePath: relativePath,
        change: facts,
        title: pullRequestTitle(correction, entry),
        body: pullRequestBody(correction, entry, siteUrl: siteUrl),
        branch: 'correction/$name-${stamp.substring(0, 14)}',
        label: 'correction',
      );
      _log('Correction: ${opened.url}');
      return _html(sentPage(config, pullRequest: opened.url));
    } on Exception catch (e) {
      _log('A correction could not be sent: $e');
      return _html(
        messagePage(
          config,
          'Not sent',
          'Something went wrong sending your correction, and it hasn\'t '
              'been sent. Please try again later'
              '${config.contact == null ? '' : ', or write to ${config.contact}'}.',
        ),
        status: 502,
      );
    }
  }

  /// The form's fields, each name with every value it was sent with; null
  /// if there's more than [maxBody] of it.
  static Future<Map<String, List<String>>?> _form(Request request) async {
    final bytes = <int>[];
    await for (final chunk in request.read()) {
      bytes.addAll(chunk);
      if (bytes.length > maxBody) return null;
    }
    return parseForm(utf8.decode(bytes, allowMalformed: true));
  }

  String _address(Request request) {
    if (trustProxy) {
      final forwarded =
          request.headers['cf-connecting-ip'] ??
          request.headers['x-forwarded-for']?.split(',').first.trim();
      if (forwarded != null && forwarded.isNotEmpty) return forwarded;
    }
    final info = request.context['shelf.io.connection_info'];
    return info is HttpConnectionInfo ? info.remoteAddress.address : 'unknown';
  }

  Response _html(String body, {int status = 200}) => Response(
    status,
    body: body,
    headers: {'content-type': 'text/html; charset=utf-8'},
  );

  Response _notFound() => _html(
    messagePage(config, 'Not found', 'There\'s nothing here.'),
    status: 404,
  );

  Response _notAllowed() =>
      Response(405, body: 'Not allowed', headers: {'allow': 'GET, POST'});
}

/// A form as browsers send it (`application/x-www-form-urlencoded`), each
/// name with all its values in order: checkboxes send a name more than once.
Map<String, List<String>> parseForm(String body) {
  final fields = <String, List<String>>{};
  for (final pair in body.split('&')) {
    if (pair.isEmpty) continue;
    final at = pair.indexOf('=');
    final String name, value;
    try {
      name = Uri.decodeQueryComponent(at < 0 ? pair : pair.substring(0, at));
      value = at < 0 ? '' : Uri.decodeQueryComponent(pair.substring(at + 1));
    } on ArgumentError {
      continue;
    }
    fields.putIfAbsent(name, () => []).add(value);
  }
  return fields;
}

String pullRequestTitle(Correction c, Entry? entry) {
  final what =
      '${c.callsign ?? 'unidentified in ${c.grid}'} '
      '${megahertz(c.outputHz)} MHz';
  return entry == null ? 'Add $what' : 'Correct $what';
}

/// The pull request's description: what's proposed against what the
/// Guide has now, what it rests on, and the note, as the person's own
/// words for the reviewer -- which are never copied into the data.
String pullRequestBody(Correction c, Entry? entry, {Uri? siteUrl}) {
  final now = <String, String?>{
    if (entry != null) ...{
      'Input': entry.input == null
          ? null
          : '${megahertz(entry.input!.value)} MHz',
      'Access tone': entry.accessTone == null
          ? null
          : describeTone(entry.accessTone!.value),
      'Modes': entry.modes == null ? null : describeModes(entry.modes!.value),
      'City': entry.city?.value,
      'State or region': entry.region?.value,
      'Country': entry.country?.value,
      'Status': entry.status?.value.name,
      'Run by': entry.owner?.value,
    },
  };
  final out = StringBuffer()
    ..writeln('Sent through the website\'s correction form. Who sent it')
    ..writeln('isn\'t recorded.')
    ..writeln();
  if (entry != null && siteUrl != null) {
    out
      ..writeln('The entry: ${siteUrl.resolve(entryPath(entry))}')
      ..writeln();
  }
  if (entry != null && entry.callsign == null && c.callsign != null) {
    out
      ..writeln('**Gives its callsign, ${_md(c.callsign!)}**: filed until now')
      ..writeln('by its square, ${entry.grid}.')
      ..writeln();
  }
  if (c.stated.isNotEmpty) {
    out
      ..writeln('| Fact | The Guide has | Proposed |')
      ..writeln('| --- | --- | --- |');
    for (final MapEntry(:key, :value) in c.stated.entries) {
      out.writeln('| $key | ${_md(now[key] ?? '—')} | ${_md(value)} |');
    }
    out.writeln();
  }
  out.writeln('**How they know:** ${c.basis.label}.');
  if (c.page != null) out.writeln('The page: <${c.page}>');
  if (c.note != null) {
    out
      ..writeln()
      ..writeln('**Their note** (for the reviewer; not part of the data):')
      ..writeln();
    for (final line in c.note!.split(RegExp(r'\r?\n'))) {
      out.writeln('> ${_md(line)}');
    }
  }
  out
    ..writeln()
    ..writeln('Before merging:')
    ..writeln()
    ..writeln('- [ ] The facts are plausible (band plan, offset, tone).')
    ..writeln('- [ ] Nothing personal in the file: no person\'s name,')
    ..writeln('      address, phone number or email.');
  if (c.page != null) {
    out
      ..writeln('- [ ] The page may be read: not on the block list, and')
      ..writeln('      its robots.txt and terms don\'t forbid it.');
  }
  return out.toString();
}

/// [text] as Markdown shows it, and with no `@` that would notify someone.
String _md(String text) => text
    .replaceAllMapped(RegExp(r'([\\`*_{}\[\]<>|#])'), (m) => '\\${m[1]}')
    .replaceAll('@', '@​');
