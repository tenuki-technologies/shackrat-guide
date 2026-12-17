import 'package:guide_crawler/guide_crawler.dart';
import 'package:test/test.dart';

ParsedPage _page(String body, [String url = 'https://club.example.org/dir/']) =>
    ParsedPage(
      '<html><head><title> A  title </title></head><body>$body</body></html>',
      Uri.parse(url),
    );

void main() {
  test('names a site by its host, without www and in lower case', () {
    expect(
      siteOf(Uri.parse('https://WWW.Club.Example.org/x')),
      'club.example.org',
    );
    expect(
      siteOf(Uri.parse('http://club.example.org:8080/')),
      'club.example.org',
    );
  });

  test('reads the title', () => expect(_page('').title, 'A title'));

  group('links', () {
    test('are resolved against the page, without their fragment', () {
      final page = _page('''
        <a href="a.html#top">A</a> <a href="/b.html">B</a>
        <a href="https://other.example.net/c?x=1">C</a>''');
      expect(page.links.map((l) => l.url.toString()), [
        'https://club.example.org/dir/a.html',
        'https://club.example.org/b.html',
        'https://other.example.net/c?x=1',
      ]);
      expect(page.links.map((l) => l.text), ['A', 'B', 'C']);
    });

    test('leave out the page itself, mail, scripts and what is not web', () {
      final page = _page('''
        <a href="#top">Top</a> <a href="./">Self</a>
        <a href="mailto:someone@example.org">Mail</a>
        <a href="javascript:go()">Go</a> <a href="ftp://x.example/f">F</a>
        <a href="">Empty</a> <a>No href</a> <a href="/real">Real</a>''');
      expect(page.links.map((l) => l.text), ['Real']);
    });

    test('count mail links without keeping an address', () {
      final page = _page(
        '<a href="mailto:a@example.org">a</a><a href="MAILTO:b@example.org">b</a>',
      );
      page.links;
      expect(page.mailtoCount, 2);
    });

    test(
      'say which section they are in, from the nearest element with an id',
      () {
        final page = _page('''
        <ol>
          <li id="ak">Alaska
            <ul><li><a href="http://a.example/">One</a></li></ul>
          </li>
          <li id="al">Alabama
            <ul><li><a href="http://b.example/">Two</a></li>
                <li><a href="http://c.example/">Three</a></li></ul>
          </li>
        </ol>''');
        expect(
          [for (final l in page.links) (l.text, l.context)],
          [('One', 'Alaska'), ('Two', 'Alabama'), ('Three', 'Alabama')],
        );
      },
    );

    test('otherwise say it from the heading above them', () {
      final page = _page('''
        <h2>First</h2><a href="/a">A</a>
        <h3> Second  group </h3><a href="/b">B</a>''');
      expect(
        [for (final l in page.links) l.context],
        ['First', 'Second group'],
      );
    });

    test('have no context where there is none', () {
      expect(_page('<a href="/a">A</a>').links.single.context, isNull);
    });
  });

  group('tables', () {
    test('take the header from the cells that are headers', () {
      final page = _page('''
        <table>
          <tr><td colspan="2">Title row</td></tr>
          <tr><th>Call</th><th>Output</th></tr>
          <tr><td>W0TEST</td><td>146.940</td></tr>
          <tr><td>W0TST2</td><td>147.000</td></tr>
        </table>''');
      final table = page.tables.single;
      expect(table.headers, ['Call', 'Output']);
      expect(table.rows, [
        ['W0TEST', '146.940'],
        ['W0TST2', '147.000'],
      ]);
    });

    test('or from a first row with no numbers in it', () {
      final page = _page('''
        <table>
          <tr><td>Call</td><td>Output</td></tr>
          <tr><td>W0TEST</td><td>146.940</td></tr>
        </table>''');
      expect(page.tables.single.headers, ['Call', 'Output']);
    });

    test('leave out a table with no header row, and one with no body', () {
      expect(
        _page(
          '<table><tr><td>146.940</td><td>W0TEST</td></tr><tr><td>1</td><td>2</td></tr></table>',
        ).tables,
        isEmpty,
      );
      expect(_page('<table><tr><th>A</th></tr></table>').tables, isEmpty);
    });

    test('repeat a cell across its colspan, and skip empty rows', () {
      final page = _page('''
        <table>
          <tr><th>A</th><th colspan="2">B</th></tr>
          <tr><td>1</td><td colspan="2">x</td></tr>
          <tr><td></td><td></td><td></td></tr>
        </table>''');
      expect(page.tables.single.headers, ['A', 'B', 'B']);
      expect(page.tables.single.rows, [
        ['1', 'x', 'x'],
      ]);
    });

    test('read a nested table as its own, and not into the outer one', () {
      final page = _page('''
        <table>
          <tr><th>Outer</th></tr>
          <tr><td>o1</td></tr>
          <tr><td>
            <table>
              <tr><th>Inner</th></tr>
              <tr><td>i1</td></tr>
            </table>
          </td></tr>
        </table>''');
      final names = [for (final t in page.tables) t.headers.single];
      expect(names, containsAll(['Outer', 'Inner']));
      final outer = page.tables.firstWhere((t) => t.headers.single == 'Outer');
      expect(outer.rows.every((r) => !r.contains('i1')), isTrue);
    });
  });

  group('what is structured and not captured', () {
    test('finds links to data files by their ending', () {
      final page = _page('''
        <a href="/list.csv">List</a> <a href="/RPT.PDF">PDF</a>
        <a href="/page.html">Page</a> <a href="/dir.name/page">Dir</a>
        <a href="/a.xlsx?v=2">Sheet</a>''');
      expect(page.dataFileLinks.map((l) => l.text), ['List', 'PDF', 'Sheet']);
      expect(
        ParsedPage.dataFileType(Uri.parse('https://x.example/a/b.KML')),
        'kml',
      );
      expect(
        ParsedPage.dataFileType(Uri.parse('https://x.example/a.b/c')),
        isNull,
      );
    });

    test('finds data embedded as JSON, and frames', () {
      final page = _page('''
        <script type="application/ld+json">{"a": 1}</script>
        <script>var x = 1;</script>
        <iframe src="https://maps.example.net/embed?x=1"></iframe>''');
      expect(page.embeddedData.single.type, 'application/ld+json');
      expect(page.embeddedData.single.bytes, 8);
      expect(page.frames.single.host, 'maps.example.net');
    });

    test('guesses at a page that builds itself with scripts', () {
      expect(
        _page(
          '<div id="app">Loading</div><script src="a.js"></script><script src="b.js"></script>',
        ).probablyNeedsScripts,
        isTrue,
      );
      expect(
        _page(
          '<p>${'words ' * 100}</p><script src="a.js"></script>',
        ).probablyNeedsScripts,
        isFalse,
      );
      expect(
        _page(
          '<table><tr><th>a</th></tr><tr><td>1</td></tr></table><script src="a.js"></script><script src="b.js"></script>',
        ).probablyNeedsScripts,
        isFalse,
      );
    });

    test('flags a notice against copying, and not an ordinary sentence', () {
      expect(
        _page(
          '<p>This directory may not be copied or reproduced without written permission.</p>',
        ).hasCopyingNotice,
        isTrue,
      );
      expect(
        _page(
          '<p>Reproduction of any kind is strictly prohibited. No part may be copied.</p>',
        ).hasCopyingNotice,
        isTrue,
      );
      expect(
        _page(
          '<p>Meets on Thursdays. Copy the minutes from the secretary.</p>',
        ).hasCopyingNotice,
        isFalse,
      );
      expect(
        _page(
          '<script>var s = "may not be copied";</script><p>Hello</p>',
        ).hasCopyingNotice,
        isFalse,
      );
    });

    test('finds links that look like terms', () {
      final page = _page(
        '<a href="/t">Terms of Use</a> <a href="/p">Privacy &amp; Terms</a> <a href="/x">Home</a>',
      );
      expect(page.termsLinks.map((l) => l.text), [
        'Terms of Use',
        'Privacy & Terms',
      ]);
    });

    test('leaves scripts and styles out of the text', () {
      final page = _page(
        '<style>p{color:red}</style><script>var a = "hidden";</script><p>Shown</p>',
      );
      expect(page.visibleText, 'Shown');
    });
  });
}
