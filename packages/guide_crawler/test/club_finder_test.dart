import 'dart:io';

import 'package:guide_crawler/guide_crawler.dart';
import 'package:test/test.dart';

final _page = Uri.parse('https://coordinator.example.org/repeaters');

ParsedPage _html(String body) =>
    ParsedPage('<html><body>$body</body></html>', _page);

/// A site on the loopback that answers `200` with a body for the paths it
/// has, `404` for the rest.
class _Site {
  _Site._(this.server) {
    server.listen((request) {
      asked.add(request.uri.path);
      final body = pages[request.uri.path];
      request.response.headers.contentType = ContentType.html;
      if (body == null) {
        request.response.statusCode = 404;
      } else {
        request.response.write(body);
      }
      request.response.close();
    });
  }

  static Future<_Site> start() async =>
      _Site._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer server;
  final asked = <String>[];
  final pages = <String, String>{};
  String get origin => 'http://127.0.0.1:${server.port}';
}

void main() {
  group('a table remembers its links', () {
    test('by row and cell, resolved against the page', () {
      final table = _html('''
        <table><tr><th>Call</th><th>Output</th><th>Owner</th></tr>
        <tr><td>W0TST</td><td>147.015</td>
            <td><a href="http://club.example.net/">The Club</a></td></tr>
        <tr><td>W0TSB</td><td>147.030</td>
            <td><a href="/about#top">Us</a></td></tr>
        <tr><td>W0TSC</td><td>147.045</td><td>Nobody</td></tr>
        </table>''').tables.single;
      expect(table.linkAt(0, 2), Uri.parse('http://club.example.net/'));
      expect(
        table.linkAt(1, 2),
        Uri.parse('https://coordinator.example.org/about'),
      );
      expect(table.linkAt(2, 2), isNull);
      expect(table.linkAt(0, 0), isNull);
      expect(table.linkAt(9, 9), isNull);
    });
  });

  group('a repeater row', () {
    RepeaterRow read(String owner, String link) => readRepeaterTable(
      _html(
        '''
            <table><tr><th>Call</th><th>Output</th><th>$owner</th></tr>
            <tr><td>W0TST</td><td>147.015</td>$link</tr></table>''',
      ).tables.single,
      page: _page,
      ledger: Ledger(),
    ).repeaters.single;

    test("takes the owner's website from the owner column", () {
      final row = read(
        'Sponsor',
        '<td><a href="http://club.example.net/">The Club</a></td>',
      );
      expect(row.ownerUrl, Uri.parse('http://club.example.net/'));
      expect(row.owner, 'The Club');
    });

    test('takes it from a "coordinated to" column too', () {
      final row = read(
        'Coordinated To',
        '<td><a href="http://club.example.net/">The Club</a></td>',
      );
      expect(row.ownerUrl, Uri.parse('http://club.example.net/'));
    });

    test('takes it from a website column', () {
      final row = read(
        'Website',
        '<td><a href="http://club.example.net/">club.example.net</a></td>',
      );
      expect(row.ownerUrl, Uri.parse('http://club.example.net/'));
    });

    test('has none where the column has no link', () {
      expect(read('Sponsor', '<td>The Club</td>').ownerUrl, isNull);
    });
  });

  group('owner links', () {
    test('make a file and read back from it', () {
      final links = [
        OwnerLink(
          callsign: 'W0TSB',
          url: Uri.parse('http://b.example.net/'),
          page: Uri.parse('https://c.example.org/r'),
          owner: 'B "Club"',
        ),
        OwnerLink(
          callsign: 'W0TST',
          url: Uri.parse('http://t.example.net/'),
          page: Uri.parse('https://c.example.org/r'),
        ),
      ];
      final back = parseOwnerLinks(encodeOwnerLinks(links));
      expect([for (final l in back) l.callsign], ['W0TSB', 'W0TST']);
      expect(back.first.owner, 'B "Club"');
      expect(back.last.owner, isNull);
      expect(back.first.url, Uri.parse('http://b.example.net/'));
    });

    test('are none from a file with none', () {
      expect(parseOwnerLinks(encodeOwnerLinks(const [])), isEmpty);
    });

    test('are not services', () {
      expect(isServiceHost(Uri.parse('https://www.facebook.com/club')), isTrue);
      expect(
        isServiceHost(Uri.parse('https://club.wixsite.com/x')),
        isFalse,
        reason: 'a site builder hosts a clubs own site',
      );
      expect(
        isServiceHost(Uri.parse('https://sites.google.com/view/club')),
        isFalse,
      );
      expect(isServiceHost(Uri.parse('https://groups.io/g/club')), isTrue);
      expect(isServiceHost(Uri.parse('https://docs.google.com/x')), isTrue);
      expect(isServiceHost(Uri.parse('https://notfacebook.com/')), isFalse);
      expect(isServiceHost(Uri.parse('https://club.example.net/')), isFalse);
    });
  });

  group('the FCC file', () {
    late Directory dir;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('fcc_test');
      File('${dir.path}/EN.dat').writeAsStringSync(
        // Fields are positional: the fifth is the call sign.
        [
          _en(
            'W0TST',
            'B',
            'Example Amateur Radio Club',
            '',
            'Exampletown',
            'OH',
          ),
          _en('W0TSB', 'B', 'Lapsed Radio Club', '', 'Elsewhere', 'IN'),
          _en('W0TSI', 'I', '', 'Pat', 'Exampletown', 'OH'),
        ].join(),
      );
      File('${dir.path}/HD.dat').writeAsStringSync(
        [_hd('W0TST', 'A'), _hd('W0TSB', 'C'), _hd('W0TSI', 'A')].join(),
      );
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('gives active organisations, with a name, city and state only', () {
      final clubs = readFccClubs(dir);
      expect(clubs.keys, ['W0TST']);
      final club = clubs['W0TST']!;
      expect(club.name, 'Example Amateur Radio Club');
      expect(club.city, 'Exampletown');
      expect(club.state, 'OH');
    });
  });

  group('finding a club', () {
    late _Site site;
    late Fetcher fetcher;
    final on = DateTime.utc(2026, 10, 12);

    setUp(() async {
      site = await _Site.start();
      site.pages['/robots.txt'] = 'User-agent: *\nAllow: /\n';
      fetcher = Fetcher(
        policy: SourcePolicy(blocked: const []),
        minDelay: Duration.zero,
        retryAfter: Duration.zero,
      );
    });
    tearDown(() async {
      fetcher.close();
      await site.server.close(force: true);
    });

    OwnerLink link(String call, String path) => OwnerLink(
      callsign: call,
      url: Uri.parse('${site.origin}$path'),
      page: _page,
    );

    const fcc = {
      'W0TST': FccClub(
        callsign: 'W0TST',
        name: 'Example Amateur Radio Club',
        city: 'Exampletown',
        state: 'OH',
      ),
      'W0TSB': FccClub(callsign: 'W0TSB', name: 'Other Radio Club'),
    };

    test(
      'keeps a club whose linked site answers, and says what it saw',
      () async {
        site.pages['/club'] = '<title>Club</title><p>Home of W0TST.</p>';
        final saved = <Club>[];

        final findings = await ClubFinder(fetcher: fetcher).find(
          links: [link('W0TST', '/club')],
          fccClubs: fcc,
          on: on,
          onFound: saved.add,
        );

        final club = findings.single.club!;
        expect(club.name, 'Example Amateur Radio Club');
        expect(club.callsign, 'W0TST');
        expect(club.website, Uri.parse('${site.origin}/club'));
        expect(club.region, 'OH');
        expect(club.found.via, 'coordinator-link');
        expect(club.found.detail, contains('names the callsign'));
        expect(saved, hasLength(1));
      },
    );

    test('says when the site does not name the callsign', () async {
      site.pages['/club'] = '<title>Club</title><p>Welcome.</p>';

      final findings = await ClubFinder(
        fetcher: fetcher,
      ).find(links: [link('W0TST', '/club')], fccClubs: fcc, on: on);

      expect(
        findings.single.club!.found.detail,
        contains('does not name the callsign'),
      );
    });

    test('leaves a link that is not an FCC club, or is a service', () async {
      site.pages['/a'] = '<p>x</p>';

      final findings = await ClubFinder(fetcher: fetcher).find(
        links: [
          link('K1ZZZ', '/a'),
          OwnerLink(
            callsign: 'W0TSB',
            url: Uri.parse('https://www.facebook.com/otherclub'),
            page: _page,
          ),
        ],
        fccClubs: fcc,
        on: on,
      );

      expect(findings.where((f) => f.club != null), isEmpty);
      expect(findings.single.skipped, contains('a service'));
      expect(site.asked, isNot(contains('/a')));
    });

    test('does not keep a site that is not there', () async {
      final findings = await ClubFinder(
        fetcher: fetcher,
      ).find(links: [link('W0TST', '/nothing')], fccClubs: fcc, on: on);

      expect(findings.single.club, isNull);
      expect(findings.single.skipped, contains('status'));
    });

    test('leaves a club already found, and tries a callsign once', () async {
      site.pages['/club'] = '<p>W0TST</p>';
      final links = [link('W0TST', '/club'), link('W0TST', '/club')];

      final again = await ClubFinder(
        fetcher: fetcher,
      ).find(links: links, fccClubs: fcc, on: on, known: {'W0TST 127.0.0.1'});
      expect(again, isEmpty);

      final once = await ClubFinder(
        fetcher: fetcher,
      ).find(links: links, fccClubs: fcc, on: on);
      expect(once, hasLength(1));
    });

    test('stops at the limit', () async {
      site.pages['/a'] = '<p>W0TST</p>';
      site.pages['/b'] = '<p>W0TSB</p>';

      final findings = await ClubFinder(fetcher: fetcher).find(
        links: [link('W0TST', '/a'), link('W0TSB', '/b')],
        fccClubs: fcc,
        on: on,
        limit: 1,
      );

      expect(findings, hasLength(1));
      expect(site.asked, isNot(contains('/b')));
    });
  });
}

/// One `EN.dat` line, with only the fields the reader may use filled in (and
/// the ones it must not -- an address, an email -- filled with things that
/// would show if they leaked).
String _en(
  String call,
  String type,
  String name,
  String first,
  String city,
  String state,
) {
  final f = List.filled(30, '');
  f[0] = 'EN';
  f[4] = call;
  f[5] = 'L';
  f[7] = name;
  f[8] = first;
  f[14] = 'leak@example.org';
  f[15] = '1 Leak Street';
  f[16] = city;
  f[17] = state;
  f[20] = 'Attn Leak';
  f[23] = type;
  return '${f.join('|')}\n';
}

String _hd(String call, String status) {
  final f = List.filled(59, '');
  f[0] = 'HD';
  f[4] = call;
  f[5] = status;
  return '${f.join('|')}\n';
}
