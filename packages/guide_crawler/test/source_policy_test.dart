import 'dart:io';

import 'package:guide_crawler/guide_crawler.dart';
import 'package:test/test.dart';

const _yaml = '''
blocked:
  - host: Banned.Example
    why: Encumbered.
  - host: private.club.example.org
    why: Its members-only pages.
''';

void main() {
  final policy = SourcePolicy.parse(_yaml);

  test('reads a host that is not blocked, with nothing said of it', () {
    expect(
      policy.allows(Uri.parse('https://club.example.org/repeaters')),
      isTrue,
    );
    expect(policy.allows(Uri.parse('http://elsewhere.example.com/')), isTrue);
  });

  test('does not read a blocked host, saying why', () {
    final why = policy.refusal(Uri.parse('https://banned.example/list'));
    expect(why, contains('banned.example'));
    expect(why, contains('Encumbered'));
  });

  test('blocks its subdomains too', () {
    expect(policy.allows(Uri.parse('https://www.banned.example/')), isFalse);
    expect(policy.allows(Uri.parse('https://a.b.Banned.Example/x')), isFalse);
    expect(
      policy.allows(Uri.parse('https://x.private.club.example.org/')),
      isFalse,
    );
    // And not the parent of a blocked subdomain.
    expect(policy.allows(Uri.parse('https://club.example.org/')), isTrue);
  });

  test('is not fooled by a trailing dot, which is the same host', () {
    expect(policy.allows(Uri.parse('https://banned.example./list')), isFalse);
    expect(policy.allows(Uri.parse('https://www.banned.example../')), isFalse);
    expect(normalizeHost('Banned.Example.'), 'banned.example');
  });

  test('is not fooled by a name that merely ends the same way', () {
    expect(policy.allows(Uri.parse('https://notbanned.example/')), isTrue);
    expect(
      policy.allows(Uri.parse('https://banned.example.evil.example/')),
      isTrue,
      reason: 'a different host; only a subdomain of a blocked one is blocked',
    );
  });

  test('is not fooled by where the name appears in an address', () {
    // The host is what's after the @, not the name in front of it.
    expect(
      policy.allows(Uri.parse('https://banned.example@club.example.org/')),
      isTrue,
    );
    expect(
      policy.allows(Uri.parse('https://club.example.org@banned.example/')),
      isFalse,
    );
    expect(
      policy.allows(Uri.parse('https://club.example.org/banned.example')),
      isTrue,
    );
  });

  test('reads only web pages', () {
    expect(policy.allows(Uri.parse('ftp://club.example.org/list')), isFalse);
    expect(policy.allows(Uri.parse('file:///etc/passwd')), isFalse);
    expect(policy.allows(Uri.parse('club.example.org/no-scheme')), isFalse);
    expect(policy.allows(Uri.parse('https:///no-host')), isFalse);
  });

  group('the file', () {
    test('needs a reason for every rule', () {
      expect(
        () => SourcePolicy.parse('blocked:\n  - host: a.example\n'),
        throwsFormatException,
      );
      expect(
        () => SourcePolicy.parse('blocked:\n  - {host: a.example, why: " "}\n'),
        throwsFormatException,
      );
    });

    test('rejects something that is not a host name', () {
      expect(
        () => SourcePolicy.parse('blocked: [{host: "a.example/page", why: x}]'),
        throwsFormatException,
      );
    });

    test('says there is no allowed list, rather than ignoring one', () {
      expect(
        () => SourcePolicy.parse('allowed: [{host: a.example, why: x}]\n'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('no allowed list'),
          ),
        ),
      );
    });

    test('empty, blocks nothing', () {
      final nothing = SourcePolicy.parse('blocked: []\n');
      expect(nothing.allows(Uri.parse('https://club.example.org/')), isTrue);
    });
  });

  test('the blocked file in the repository parses, and blocks every host in '
      'it, however it is written', () {
    final file = File('../../sources/blocked.yaml');
    final real = SourcePolicy.parse(file.readAsStringSync());
    expect(real.blocked, isNotEmpty);
    for (final rule in real.blocked) {
      for (final url in [
        'https://${rule.host}/',
        'https://www.${rule.host}/anything/at/all',
        'https://${rule.host.toUpperCase()}/api/export.php',
        'https://${rule.host}./',
        'http://m.${rule.host}/',
      ]) {
        expect(real.allows(Uri.parse(url)), isFalse, reason: url);
      }
    }
  });
}
