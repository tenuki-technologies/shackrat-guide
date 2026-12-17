import 'dart:convert';

import 'package:http/http.dart' as http;

/// Asks Cloudflare Turnstile whether the form was sent by a person: the
/// answer the widget on the page got ([response]), checked with [secret].
/// Only the check's own answer is sent, and the address it came from.
class Turnstile {
  Turnstile({required this.siteKey, required this.secret, http.Client? client})
    : _client = client ?? http.Client();

  /// The key the page's widget is given; public.
  final String siteKey;
  final String secret;
  final http.Client _client;

  static final _verify = Uri.parse(
    'https://challenges.cloudflare.com/turnstile/v0/siteverify',
  );

  /// Whether Cloudflare says [response] is good. Anything else -- no answer,
  /// an error, a refusal -- is no.
  Future<bool> passes(String? response, {String? remoteIp}) async {
    if (response == null || response.isEmpty || response.length > 2048) {
      return false;
    }
    try {
      final reply = await _client.post(
        _verify,
        body: {'secret': secret, 'response': response, 'remoteip': ?remoteIp},
      );
      if (reply.statusCode != 200) return false;
      final json = jsonDecode(reply.body);
      return json is Map && json['success'] == true;
    } on Exception {
      return false;
    }
  }
}

/// How many corrections one address may send in a while: [limit] in
/// [window]. Kept in memory only, and forgotten when the window passes, so
/// no address is stored for longer than it takes.
class RateLimit {
  RateLimit({
    this.limit = 5,
    this.window = const Duration(hours: 1),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final int limit;
  final Duration window;
  final DateTime Function() _clock;
  final _seen = <String, List<DateTime>>{};

  /// Whether [address] may send another, counting this one if it may.
  bool allow(String address) {
    final now = _clock();
    _seen.removeWhere((_, times) {
      times.removeWhere((t) => now.difference(t) >= window);
      return times.isEmpty;
    });
    final times = _seen.putIfAbsent(address, () => []);
    if (times.length >= limit) return false;
    times.add(now);
    return true;
  }
}
