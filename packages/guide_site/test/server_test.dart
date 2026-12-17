import 'dart:convert';

import 'package:guide_crawler/guide_crawler.dart' show SourcePolicy;
import 'package:guide_data/guide_data.dart';
import 'package:guide_site/guide_site.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import 'fake_github.dart';
import 'helpers.dart';

void main() {
  final listing = Listing([
    said(
      'club.example.org',
      tone: const Ctcss(100),
      inputHz: 146340000,
      location: const Location(city: 'Des Moines', region: 'IA'),
    ),
    said(
      'other.example.org',
      callsign: null,
      grid: 'EN31',
      outputHz: 147000000,
    ),
  ]);
  final policy = SourcePolicy.parse('''
blocked:
  - host: forbidden.example
    why: its terms forbid copying
''');

  late FakeGitHub github;
  late List<String> logged;

  Site site({
    bool sending = true,
    Turnstile? turnstile,
    RateLimit? rateLimit,
    String? failOn,
  }) {
    github = FakeGitHub(failOn: failOn);
    logged = [];
    return Site(
      listing: () => listing,
      config: SiteConfig(
        dataRepository: 'o/data',
        contact: 'corrections@example.org',
        turnstileSiteKey: turnstile?.siteKey,
        takingCorrections: sending,
      ),
      policy: policy,
      repository: sending
          ? DataRepository(
              repository: 'o/data',
              token: 't',
              client: github.client,
            )
          : null,
      turnstile: turnstile,
      rateLimit: rateLimit,
      siteUrl: Uri.parse('https://guide.example.org/'),
      clock: () => DateTime.utc(2026, 12, 16, 12),
      log: logged.add,
    );
  }

  Future<(int, String, Map<String, String>)> get(Site s, String path) async {
    final r = await s.handler(Request('GET', Uri.parse('http://x$path')));
    return (r.statusCode, await r.readAsString(), r.headers);
  }

  Future<(int, String)> post(Site s, String path, Map<String, Object> f) async {
    final body = [
      for (final MapEntry(:key, :value) in f.entries)
        for (final v in value is List ? value : [value])
          '${Uri.encodeQueryComponent(key)}=${Uri.encodeQueryComponent('$v')}',
    ].join('&');
    final r = await s.handler(
      Request(
        'POST',
        Uri.parse('http://x$path'),
        body: body,
        headers: {'content-type': 'application/x-www-form-urlencoded'},
      ),
    );
    return (r.statusCode, await r.readAsString());
  }

  const good = {'tone': '103.5', 'basis': 'owner', 'agree': 'yes'};

  group('reading', () {
    test('the home page says how many, under a strict policy', () async {
      final (status, body, headers) = await get(site(), '/');
      expect(status, 200);
      expect(body, contains('2 amateur radio repeaters'));
      expect(body, contains('CC BY 4.0'));
      expect(
        headers['content-security-policy'],
        contains("default-src 'self'"),
      );
      expect(headers['x-content-type-options'], 'nosniff');
    });

    test('the style sheet and robots.txt', () async {
      expect((await get(site(), '/style.css')).$1, 200);
      final (_, robots, _) = await get(site(), '/robots.txt');
      expect(robots, contains('Disallow: /r/*/correct'));
    });

    test('search finds, and shows the question safely', () async {
      final (_, found, _) = await get(site(), '/search?q=des+moines');
      expect(found, contains('href="/r/w0tst/146.940"'));
      final (_, script, _) = await get(site(), '/search?q=%3Cscript%3E');
      expect(script, isNot(contains('<script>')));
      expect(script, contains('&lt;script&gt;'));
    });

    test('an entry shows each source and where it was read', () async {
      final (status, body, _) = await get(site(), '/r/w0tst/146.940');
      expect(status, 200);
      expect(body, contains('W0TST 146.940 MHz'));
      expect(body, contains('100.0 Hz'));
      expect(body, contains('https://club.example.org/repeaters'));
      expect(body, contains('2026-10-12'));
      expect(body, contains('href="/r/w0tst/146.940/correct"'));
    });

    test('a repeater with no callsign asks for one', () async {
      final (status, body, _) = await get(
        site(),
        '/r/_unidentified/en31/147.000',
      );
      expect(status, 200);
      expect(body, contains('filed by where it is (EN31)'));
    });

    test('nothing is found where nothing is', () async {
      expect((await get(site(), '/r/w0tst/1.000')).$1, 404);
      expect((await get(site(), '/r/../../etc/passwd')).$1, 404);
      expect((await get(site(), '/nowhere')).$1, 404);
    });
  });

  group('a correction', () {
    test(
      'the form says what we have now, and asks no one who they are',
      () async {
        final (status, body, _) = await get(site(), '/r/w0tst/146.940/correct');
        expect(status, 200);
        expect(body, contains('Now: 100.0 Hz, from club.example.org.'));
        expect(body, contains('We don\'t ask who you'));
        expect(body, isNot(contains('name="email"')));
        expect(body, contains('corrections@example.org'));
      },
    );

    test('becomes a pull request, and the person is shown it', () async {
      final s = site();
      final (status, body) = await post(s, '/r/w0tst/146.940/correct', {
        ...good,
        'note': 'Changed in May. Ask @someone',
      });
      expect(status, 200);
      expect(body, contains('https://github.com/o/data/pull/1'));
      final pr = github.pulls.single;
      expect(pr['title'], 'Correct W0TST 146.940 MHz');
      expect(pr['head'], 'correction/w0tst-146.940-20261216120000');
      final description = pr['body'] as String;
      expect(description, contains('| Access tone | 100.0 Hz | 103.5 Hz |'));
      expect(
        description,
        contains('https://guide.example.org/r/w0tst/146.940'),
      );
      expect(description, contains('> Changed in May. Ask @​someone'));
      final file = SourceFacts.fromYaml(
        github.branches.values.single['facts/w0tst/146.940/community.yaml']!,
      );
      expect((file.accessTone! as Ctcss).hz, 103.5);
      expect(
        file.pages.single.url.toString(),
        'https://github.com/o/data/pull/1',
      );
      expect(file.toYaml(), isNot(contains('Changed in May')));
      expect(logged.single, contains('pull/1'));
    });

    test('adds a repeater the Guide does not have', () async {
      final s = site();
      final (status, _) = await post(s, '/add', {
        'callsign': 'KD0NEW',
        'output': '442.100',
        'input': '+5',
        'basis': 'onAir',
        'agree': 'yes',
      });
      expect(status, 200);
      expect(github.pulls.single['title'], 'Add KD0NEW 442.100 MHz');
      final file = SourceFacts.fromYaml(
        github.branches.values.single['facts/kd0new/442.100/community.yaml']!,
      );
      expect(file.inputHz, 447100000);
    });

    test('is shown again, as it was sent, when something is wrong', () async {
      final s = site();
      final (status, body) = await post(s, '/r/w0tst/146.940/correct', {
        'tone': 'loud',
        'city': '"><script>x</script>',
        'basis': 'owner',
        'agree': 'yes',
      });
      expect(status, 400);
      expect(body, contains('A CTCSS tone in hertz'));
      expect(body, contains('value="&quot;&gt;&lt;script&gt;'));
      expect(body, isNot(contains('<script>x')));
      expect(github.requests, isEmpty);
    });

    test('is not taken from a page on the block list', () async {
      final (status, body) = await post(site(), '/r/w0tst/146.940/correct', {
        ...good,
        'basis': 'page',
        'page': 'https://forbidden.example/repeaters',
      });
      expect(status, 400);
      expect(body, contains('its terms forbid copying'));
    });

    test(
      'a program that fills in the trap is thanked, and nothing sent',
      () async {
        final s = site();
        final (status, _) = await post(s, '/r/w0tst/146.940/correct', {
          ...good,
          'website': 'http://spam.example',
        });
        expect(status, 200);
        expect(github.requests, isEmpty);
      },
    );

    test('needs Turnstile to say a person sent it, when it is there', () async {
      String? asked;
      Turnstile turnstile(bool success) => Turnstile(
        siteKey: 'site-key',
        secret: 's',
        client: MockClient((request) async {
          asked = request.body;
          return http.Response(jsonEncode({'success': success}), 200);
        }),
      );
      final refused = site(turnstile: turnstile(false));
      final (status, body) = await post(refused, '/r/w0tst/146.940/correct', {
        ...good,
        'cf-turnstile-response': 'token',
      });
      expect(status, 400);
      expect(body, contains('couldn&#39;t confirm a person'));
      expect(body, contains('data-sitekey="site-key"'));
      expect(github.requests, isEmpty);
      expect(asked, contains('response=token'));

      final passed = site(turnstile: turnstile(true));
      final (ok, _) = await post(passed, '/r/w0tst/146.940/correct', {
        ...good,
        'cf-turnstile-response': 'token',
      });
      expect(ok, 200);
      expect(github.pulls, hasLength(1));
    });

    test('a missing Turnstile answer is no', () async {
      final t = Turnstile(
        siteKey: 'k',
        secret: 's',
        client: MockClient((_) async => throw Exception('not asked')),
      );
      expect(await t.passes(null), isFalse);
      expect(await t.passes(''), isFalse);
    });

    test('too many from one place are asked to wait', () async {
      final s = site(rateLimit: RateLimit(limit: 1));
      expect((await post(s, '/r/w0tst/146.940/correct', good)).$1, 200);
      expect((await post(s, '/r/w0tst/146.940/correct', good)).$1, 429);
      expect(github.pulls, hasLength(1));
    });

    test('a form being put right is not counted', () async {
      final s = site(rateLimit: RateLimit(limit: 1));
      expect(
        (await post(s, '/r/w0tst/146.940/correct', {'tone': 'x'})).$1,
        400,
      );
      expect((await post(s, '/r/w0tst/146.940/correct', good)).$1, 200);
    });

    test('says so when GitHub fails, and offers the address', () async {
      final s = site(failOn: 'POST /repos/o/data/pulls');
      final (status, body) = await post(s, '/r/w0tst/146.940/correct', good);
      expect(status, 502);
      expect(body, contains('hasn&#39;t been sent'));
      expect(body, contains('corrections@example.org'));
      expect(logged.single, contains('could not be sent'));
    });

    test('is only shown when the site is not sending', () async {
      final s = site(sending: false);
      final (status, body) = await post(s, '/r/w0tst/146.940/correct', good);
      expect(status, 200);
      expect(body, contains('source: &quot;community&quot;'));
      expect(github.requests, isEmpty);
    });

    test('too long a form is refused', () async {
      final (status, _) = await post(site(), '/r/w0tst/146.940/correct', {
        ...good,
        'note': 'x' * (Site.maxBody + 1),
      });
      expect(status, 413);
    });
  });

  group('the rate limit', () {
    test('forgets an address once its window has passed', () {
      var now = DateTime.utc(2026);
      final limit = RateLimit(limit: 1, clock: () => now);
      expect(limit.allow('a'), isTrue);
      expect(limit.allow('a'), isFalse);
      expect(limit.allow('b'), isTrue);
      now = now.add(const Duration(hours: 1));
      expect(limit.allow('a'), isTrue);
    });
  });

  test('a form with a name sent twice keeps both', () {
    expect(parseForm('mode=fm&mode=dmr&city=Des+Moines&bad=%E0%A4%A'), {
      'mode': ['fm', 'dmr'],
      'city': ['Des Moines'],
    });
  });
}
