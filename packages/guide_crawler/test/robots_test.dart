import 'package:guide_crawler/guide_crawler.dart';
import 'package:test/test.dart';

const _agent = 'ShackRatGuide/0.1';

void main() {
  bool allows(String robots, String path, {String agent = _agent}) =>
      RobotsTxt.parse(robots).allows(agent, path);

  group('the groups', () {
    test('applies the group for * to a crawler that is not named', () {
      const robots = '''
User-agent: *
Disallow: /private/
''';
      expect(allows(robots, '/private/a'), isFalse);
      expect(allows(robots, '/public/a'), isTrue);
    });

    test('applies the group naming us, and not * as well', () {
      const robots = '''
User-agent: *
Disallow: /

User-agent: ShackRatGuide
Disallow: /private/
''';
      expect(allows(robots, '/public'), isTrue);
      expect(allows(robots, '/private/x'), isFalse);
    });

    test(
      'matches our name without regard to case, and by the product token',
      () {
        const robots = 'user-agent: SHACKRATGUIDE\nDISALLOW: /x\n';
        expect(allows(robots, '/x'), isFalse);
        expect(
          allows(robots, '/x', agent: 'ShackRatGuide/9.9 (+contact)'),
          isFalse,
        );
        expect(allows(robots, '/x', agent: 'SomeoneElse/1.0'), isTrue);
      },
    );

    test('lets other crawlers\' groups alone', () {
      const robots = '''
User-agent: Googlebot
Disallow: /

User-agent: *
Disallow: /assets/
''';
      expect(allows(robots, '/page.html'), isTrue);
    });

    test('shares one group between consecutive user-agent lines', () {
      const robots = '''
User-agent: OtherBot
User-agent: ShackRatGuide
Disallow: /shared/
''';
      expect(allows(robots, '/shared/a'), isFalse);
    });

    test('allows everything where no group applies', () {
      expect(allows('User-agent: Other\nDisallow: /\n', '/a'), isTrue);
      expect(allows('', '/a'), isTrue);
    });

    test('ignores a rule before any user-agent line', () {
      expect(allows('Disallow: /\nUser-agent: *\nAllow: /\n', '/a'), isTrue);
    });
  });

  group('the rules', () {
    test('an empty disallow disallows nothing', () {
      expect(allows('User-agent: *\nDisallow:\n', '/a'), isTrue);
    });

    test('a disallow of / disallows everything', () {
      expect(allows('User-agent: *\nDisallow: /\n', '/'), isFalse);
      expect(allows('User-agent: *\nDisallow: /\n', '/a/b?c=d'), isFalse);
    });

    test('matches from the start of the path, not anywhere in it', () {
      const robots = 'User-agent: *\nDisallow: /trsc/\n';
      expect(allows(robots, '/trsc/page'), isFalse);
      expect(allows(robots, '/a/trsc/page'), isTrue);
      expect(
        allows(robots, '/trsc'),
        isTrue,
        reason: 'the slash is part of it',
      );
    });

    test('the longest matching rule wins', () {
      const robots = '''
User-agent: *
Disallow: /dir/
Allow: /dir/open/
''';
      expect(allows(robots, '/dir/closed'), isFalse);
      expect(allows(robots, '/dir/open/page'), isTrue);
    });

    test('an allow wins a tie', () {
      const robots = 'User-agent: *\nDisallow: /page\nAllow: /page\n';
      expect(allows(robots, '/page'), isTrue);
      const reversed = 'User-agent: *\nAllow: /page\nDisallow: /page\n';
      expect(allows(reversed, '/page'), isTrue);
    });

    test('* matches any run, and \$ the end', () {
      const robots = '''
User-agent: *
Disallow: /*.pdf\$
Disallow: /a*/secret
''';
      expect(allows(robots, '/docs/list.pdf'), isFalse);
      expect(allows(robots, '/docs/list.pdf?x=1'), isTrue);
      expect(allows(robots, '/docs/list.pdfs'), isTrue);
      expect(allows(robots, '/abc/secret'), isFalse);
      expect(allows(robots, '/b/secret'), isTrue);
    });

    test('takes the query as part of the path', () {
      const robots = 'User-agent: *\nDisallow: /search?\n';
      expect(allows(robots, '/search?q=x'), isFalse);
      expect(allows(robots, '/search'), isTrue);
    });

    test('is case sensitive in the path', () {
      expect(allows('User-agent: *\nDisallow: /Private\n', '/private'), isTrue);
    });

    test('reads comments, blank lines, odd spacing and CRLF', () {
      const robots =
          '# a comment\r\n\r\nUser-agent:   *   # everyone\r\nDisallow:/a  \r\n';
      expect(allows(robots, '/a'), isFalse);
      expect(allows(robots, '/b'), isTrue);
    });

    test('ignores what it does not understand', () {
      const robots = '''
Sitemap: http://example.org/sitemap.xml
User-agent: *
Host: example.org
Noindex: /x
Disallow: /y
Disallow
:::
''';
      expect(allows(robots, '/y'), isFalse);
      expect(allows(robots, '/x'), isTrue);
    });
  });

  group('crawl delay', () {
    test('is read from our group, in seconds', () {
      final robots = RobotsTxt.parse(
        'User-agent: *\nCrawl-delay: 2\nUser-agent: ShackRatGuide\nCrawl-delay: 10.5\n',
      );
      expect(robots.crawlDelay(_agent), const Duration(milliseconds: 10500));
      expect(robots.crawlDelay('Other/1'), const Duration(seconds: 2));
    });

    test('is none where it is not said, or is nonsense', () {
      expect(
        RobotsTxt.parse('User-agent: *\nDisallow: /a\n').crawlDelay(_agent),
        isNull,
      );
      expect(
        RobotsTxt.parse(
          'User-agent: *\nCrawl-delay: soon\n',
        ).crawlDelay(_agent),
        isNull,
      );
      expect(
        RobotsTxt.parse('User-agent: *\nCrawl-delay: -3\n').crawlDelay(_agent),
        isNull,
      );
    });
  });

  group('when there is no robots.txt to read', () {
    test('a 404 puts no restriction', () {
      final robots = RobotsTxt.forStatus(404);
      expect(robots.allows(_agent, '/anything'), isTrue);
      expect(RobotsTxt.forStatus(403).allows(_agent, '/a'), isTrue);
      expect(RobotsTxt.forStatus(410).allows(_agent, '/a'), isTrue);
    });

    test('a server error refuses everything until it answers', () {
      for (final status in [500, 502, 503, 504, 599]) {
        expect(
          RobotsTxt.forStatus(status).allows(_agent, '/a'),
          isFalse,
          reason: '$status',
        );
      }
    });

    test('no answer at all refuses everything', () {
      expect(RobotsTxt.forStatus(null).allows(_agent, '/a'), isFalse);
    });

    test('a request to slow down is not an answer, so it refuses too', () {
      expect(RobotsTxt.forStatus(429).allows(_agent, '/a'), isFalse);
    });
  });
}
