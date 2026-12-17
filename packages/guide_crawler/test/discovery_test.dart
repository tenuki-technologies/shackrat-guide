import 'package:guide_crawler/guide_crawler.dart';
import 'package:test/test.dart';

final _home = Uri.parse('https://club.example.org/');

ParsedPage _page(String body) =>
    ParsedPage('<html><body>$body</body></html>', _home);

List<String> _paths(ParsedPage page, {Set<String> seen = const {}}) => [
  for (final c in listingCandidates(
    page,
    sites: {'club.example.org'},
    seen: seen,
  ))
    c.url.path,
];

void main() {
  group('which pages look like listings', () {
    test('puts the directory before a page about coordination', () {
      final page = _page('''
        <a href="/frequency-coordination/">Frequency Coordination</a>
        <a href="/repeater-directory/">Repeater directory</a>
        <a href="/search/">Search the repeater list</a>''');
      final found = _paths(page);
      expect(found.first, anyOf('/repeater-directory/', '/search/'));
      expect(found.last, '/frequency-coordination/');
    });

    test('leaves out a page that is about how to, forms or policy', () {
      final page = _page('''
        <a href="/how-to-coordinate-a-repeater/">How to coordinate a repeater</a>
        <a href="/forms/">Repeater coordination forms</a>
        <a href="/policy/">Repeater policy</a>
        <a href="/procedures/">Coordination procedures</a>
        <a href="/minutes/">Meeting minutes: repeater list</a>
        <a href="/repeaters/">Repeaters</a>''');
      expect(_paths(page), ['/repeaters/']);
    });

    test('does not call a directors page a directory', () {
      final page = _page('''
        <a href="/directors/">Board of Directors</a>
        <a href="/directory/">Directory</a>''');
      expect(_paths(page), ['/directory/']);
    });

    test('leaves out a page about one repeater, linked by its id', () {
      final page = _page('''
        <a href="/repeaters/details/?id=7">W0TEST repeater</a>
        <a href="/repeaters/">Repeater directory</a>''');
      expect(_paths(page), ['/repeaters/']);
    });

    test('leaves out pages already read, data files and other sites', () {
      final page = _page(
        '''
        <a href="/repeaters/">Repeater directory</a>
        <a href="/list.csv">Repeater list</a>
        <a href="https://other.example.net/repeaters/">Repeater directory</a>''',
      );
      expect(
        _paths(page, seen: {'https://club.example.org/repeaters/'}),
        isEmpty,
      );
    });
  });

  group('a page that is only frames', () {
    test('reads both kinds of frame, as where the page loads from', () {
      final inline = _page('<iframe src="/a.html"></iframe>');
      expect(inline.frames.map((f) => f.path), ['/a.html']);
      // A frame counts inside a frameset, which is where one is.
      final set = ParsedPage(
        '<html><frameset cols="*,*"><frame src="b.html"><frame src="c.html">'
        '</frameset></html>',
        _home,
      );
      expect(set.frames.map((f) => f.path), ['/b.html', '/c.html']);
    });

    test('has its own site\'s frames read, as pages', () {
      final page = ParsedPage('''
        <html><head><title>Council</title></head>
        <frameset rows="60,*">
          <frame src="top.html"><frame src="menu.html">
          <frame src="https://elsewhere.example.net/ad.html">
        </frameset></html>''', _home);
      expect(page.visibleText, isEmpty);
      expect(_paths(page), ['/top.html', '/menu.html']);
    });

    test('puts a frame whose name says it is the list first', () {
      final page = ParsedPage('''
        <frameset cols="20%,*"><frame src="nav.html">
          <frame src="repeater-list.html"></frameset>''', _home);
      expect(_paths(page).first, '/repeater-list.html');
    });

    test('is not how an ordinary page with an inline frame is read', () {
      final page = _page(
        '<p>${'Plenty of words about the club and its meetings. ' * 20}</p>'
        '<iframe src="/calendar-widget.html"></iframe>',
      );
      expect(_paths(page), isEmpty);
    });

    test('notes only a frame of another site', () {
      // The scan reads a site's own frames as pages and notes the rest.
      final page = _page(
        '<iframe src="/own.html"></iframe>'
        '<iframe src="https://maps.example.net/embed"></iframe>',
      );
      expect(
        page.frames
            .where((f) => siteOf(f) != 'club.example.org')
            .map((f) => f.host),
        ['maps.example.net'],
      );
    });
  });
}
