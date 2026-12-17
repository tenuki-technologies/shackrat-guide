import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

String collapse(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

/// A site's name as the crawler compares it: its host without `www.`, in
/// lower case, so `www.Example.org` and `example.org` are one site.
String siteOf(Uri url) {
  final host = url.host.toLowerCase();
  return host.startsWith('www.') ? host.substring(4) : host;
}

/// A link on a page, and where on the page it was: [context] is the label
/// of the section it sits in -- the text that leads the nearest enclosing
/// element with an id (`Alaska`, for a list item `<li id="ak">Alaska ...`),
/// or else the heading above it.
class PageLink {
  const PageLink(this.url, this.text, this.context);

  /// Resolved against the page, without a fragment.
  final Uri url;

  /// What the link says, whitespace collapsed.
  final String text;

  final String? context;
}

/// A table's header cells, and each row under it as the text of its cells.
class TableData {
  const TableData(this.headers, this.rows, [this.cellLinks = const []]);

  final List<String> headers;
  final List<List<String>> rows;

  /// For each row, for each of its cells, the first web link in the cell
  /// (resolved against the page), or null. Empty when the table was made
  /// without them; otherwise parallel to [rows].
  final List<List<Uri?>> cellLinks;

  /// The link in [row]'s cell [column], if there is one.
  Uri? linkAt(int row, int column) =>
      row < cellLinks.length && column < cellLinks[row].length
      ? cellLinks[row][column]
      : null;
}

/// An embedded script of data -- JSON, or JSON-LD -- that isn't a program.
class EmbeddedData {
  const EmbeddedData(this.type, this.bytes);

  final String type;
  final int bytes;
}

/// A web page, read for what's on it: links, tables, and the structured
/// things that aren't either. All generic -- it finds things by their
/// shape, never by whose page it is.
class ParsedPage {
  ParsedPage(String body, this.url) : _document = html_parser.parse(body);

  /// Where the page is, which its relative links are relative to.
  final Uri url;
  final Document _document;

  /// Mail links, counted and not kept: an address is a person's.
  int mailtoCount = 0;

  String get title => collapse(_document.querySelector('title')?.text ?? '');

  /// The page's headings, `h1` to `h3`, in order, and anything marked as a
  /// title by its class (`<div class="header_title">`, as older sites
  /// write a heading): what a page says it is, as against what it mentions.
  late final List<String> headings = [
    for (final e in _document.querySelectorAll(
      'h1, h2, h3, [class*="title"], [class*="header"]',
    ))
      if (collapse(e.text) case final t when t.isNotEmpty && t.length <= 200) t,
  ];

  /// Every web link, in the order they appear, each with its context. A
  /// link to the page itself (`#top`) isn't one.
  late final List<PageLink> links = _links();

  List<PageLink> _links() {
    final found = <PageLink>[];
    String? heading;
    void walk(Node node) {
      if (node is Element) {
        final name = node.localName;
        if (name == 'script' || name == 'style') return;
        if (name != null && RegExp(r'^h[1-6]$').hasMatch(name)) {
          heading = collapse(node.text);
        }
        if (name == 'a') {
          final href = node.attributes['href']?.trim();
          if (href != null && href.isNotEmpty) {
            if (href.toLowerCase().startsWith('mailto:')) {
              mailtoCount++;
            } else {
              final link = _resolve(href);
              if (link != null &&
                  link.removeFragment() != url.removeFragment()) {
                found.add(
                  PageLink(
                    link.removeFragment(),
                    collapse(node.text),
                    _contextOf(node) ?? heading,
                  ),
                );
              }
            }
          }
        }
      }
      for (final child in node.nodes) {
        walk(child);
      }
    }

    walk(_document);
    return found;
  }

  Uri? _resolve(String href) {
    try {
      final resolved = url.resolve(href);
      return resolved.scheme == 'http' || resolved.scheme == 'https'
          ? resolved
          : null;
    } on FormatException {
      return null;
    }
  }

  static String? _contextOf(Element link) {
    for (Element? e = link.parent; e != null; e = e.parent) {
      if (e.id.isEmpty) continue;
      final label = _leadingText(e);
      if (label.isNotEmpty) return label;
    }
    return null;
  }

  /// The text that leads [element], before its first child element, cut
  /// short: a section's name, not its contents.
  static String _leadingText(Element element) {
    final buffer = StringBuffer();
    for (final child in element.nodes) {
      if (child is Element) break;
      if (child is Text) buffer.write(child.text);
    }
    final text = collapse(buffer.toString());
    return text.length > 60 ? text.substring(0, 60) : text;
  }

  /// Every table with a header row: the first row with header cells, or
  /// else a first row that has no number in it. A table without one isn't
  /// read.
  late final List<TableData> tables = _tables();

  List<TableData> _tables() {
    final result = <TableData>[];
    for (final table in _document.querySelectorAll('table')) {
      final rows = [
        for (final tr in table.querySelectorAll('tr'))
          if (_tableOf(tr) == table) tr,
      ];
      if (rows.length < 2) continue;
      final cells = [for (final tr in rows) _cellsOf(tr)];
      final links = [for (final tr in rows) _linksOf(tr)];
      // A header after the rows it heads: a script that builds a table can
      // leave its `thead` last in the document, and the browser still shows
      // it first. What the `thead` says is the header, and the rest are rows.
      final inHead = [for (final tr in rows) tr.parent?.localName == 'thead'];
      final lastHead = inHead.lastIndexOf(true);
      if (lastHead > 0 &&
          inHead.contains(false) &&
          inHead.indexOf(false) < inHead.indexOf(true) &&
          rows[lastHead].children.any((c) => c.localName == 'th')) {
        final keep = [
          for (var i = 0; i < cells.length; i++)
            if (!inHead[i] &&
                rows[i].parent?.localName != 'tfoot' &&
                cells[i].any((c) => c.isNotEmpty))
              i,
        ];
        result.add(
          TableData(
            cells[lastHead],
            [for (final i in keep) cells[i]],
            [for (final i in keep) links[i]],
          ),
        );
        continue;
      }
      // A title row -- one thing, across the table -- isn't the header.
      var first = 0;
      while (first < cells.length - 1 && _isTitleRow(cells[first])) {
        first++;
      }
      var headerAt = -1;
      for (var i = first; i < rows.length; i++) {
        if (rows[i].children.any((c) => c.localName == 'th')) {
          headerAt = i;
          break;
        }
      }
      if (headerAt < 0) {
        headerAt = cells[first].any((c) => RegExp(r'\d').hasMatch(c))
            ? -1
            : first;
      }
      if (headerAt < 0) continue;
      final keep = [
        for (var i = headerAt + 1; i < cells.length; i++)
          if (cells[i].any((c) => c.isNotEmpty)) i,
      ];
      result.add(
        TableData(
          cells[headerAt],
          [for (final i in keep) cells[i]],
          [for (final i in keep) links[i]],
        ),
      );
    }
    return result;
  }

  /// The table [row] belongs to: not an outer one, for a nested table.
  static Element? _tableOf(Element row) {
    for (Element? e = row.parent; e != null; e = e.parent) {
      if (e.localName == 'table') return e;
    }
    return null;
  }

  /// A row that says one thing across the table: several cells (a
  /// `colspan` makes them) that, empty ones left out, are all the same
  /// text. A table of one column has no title rows, only rows.
  static bool _isTitleRow(List<String> cells) =>
      cells.length >= 2 && cells.where((c) => c.isNotEmpty).toSet().length <= 1;

  /// [element]'s text with a space wherever a line break or another
  /// element begins or ends: `145.25<br>K4JS` is two words, not one.
  static String _spacedText(Node node) {
    final buffer = StringBuffer();
    void walk(Node n) {
      if (n is Text) {
        buffer.write(n.text);
      } else if (n is Element) {
        final name = n.localName;
        if (name == 'script' || name == 'style') return;
        final inline = const {
          'span',
          'a',
          'b',
          'i',
          'u',
          'em',
          'strong',
          'font',
          'small',
          'sup',
          'sub',
        };
        if (!inline.contains(name)) buffer.write(' ');
        for (final child in n.nodes) {
          walk(child);
        }
        if (!inline.contains(name)) buffer.write(' ');
      }
    }

    walk(node);
    return collapse(buffer.toString());
  }

  /// The first web link in each cell of [row], as [_cellsOf] lays the cells
  /// out (a cell across columns repeats its link).
  List<Uri?> _linksOf(Element row) {
    final links = <Uri?>[];
    for (final cell in row.children) {
      if (cell.localName != 'td' && cell.localName != 'th') continue;
      final href = cell.querySelector('a[href]')?.attributes['href'];
      final link = href == null ? null : _resolve(href.trim());
      final span = int.tryParse(cell.attributes['colspan'] ?? '') ?? 1;
      for (var i = 0; i < span.clamp(1, 20); i++) {
        links.add(link?.removeFragment());
      }
    }
    return links;
  }

  static List<String> _cellsOf(Element row) {
    final cells = <String>[];
    for (final cell in row.children) {
      if (cell.localName != 'td' && cell.localName != 'th') continue;
      final text = _spacedText(cell);
      final span = int.tryParse(cell.attributes['colspan'] ?? '') ?? 1;
      for (var i = 0; i < span.clamp(1, 20); i++) {
        cells.add(text);
      }
    }
    return cells;
  }

  /// The page's text, without scripts and styles.
  late final String visibleText = _visibleText();

  String _visibleText() {
    final buffer = StringBuffer();
    void walk(Node node) {
      if (node is Element) {
        final name = node.localName;
        if (name == 'script' || name == 'style' || name == 'noscript') return;
      }
      if (node is Text) buffer.write(' ${node.text}');
      for (final child in node.nodes) {
        walk(child);
      }
    }

    final body = _document.body;
    if (body != null) walk(body);
    return collapse(buffer.toString());
  }

  /// Embedded JSON: data in the page that a browser reads and we don't.
  late final List<EmbeddedData> embeddedData = [
    for (final script in _document.querySelectorAll('script'))
      if ((script.attributes['type'] ?? '').toLowerCase().contains('json'))
        EmbeddedData(
          script.attributes['type']!.toLowerCase(),
          script.text.length,
        ),
  ];

  /// Where frames on the page load from: inline frames, and the pages of a
  /// frameset, which is how a page from before CSS can hold nothing but them.
  late final List<Uri> frames = [
    for (final frame in _document.querySelectorAll('iframe, frame'))
      if (frame.attributes['src'] case final src?) ?_resolve(src),
  ];

  /// Where the page sends the browser at once, if it does: a `<meta
  /// http-equiv="refresh" content="0; url=...">`, which a fetcher that
  /// follows only HTTP redirects would take for an empty page. Only a short
  /// wait counts (five seconds or less); a page that says "we've moved,
  /// redirecting in 30 seconds" is a page, and has words.
  late final Uri? metaRefresh = _metaRefresh();

  Uri? _metaRefresh() {
    for (final meta in _document.querySelectorAll('meta')) {
      if ((meta.attributes['http-equiv'] ?? '').toLowerCase() != 'refresh') {
        continue;
      }
      final match = RegExp(
        r'''^\s*(\d+(?:\.\d+)?)\s*[;,]\s*(?:url\s*=\s*)?['"]?([^'"]+?)['"]?\s*$''',
        caseSensitive: false,
      ).firstMatch(meta.attributes['content'] ?? '');
      if (match == null || double.parse(match.group(1)!) > 5) continue;
      return _resolve(match.group(2)!.trim());
    }
    return null;
  }

  /// Scripts that load from a file, as opposed to inline.
  int get scriptFiles => _document
      .querySelectorAll('script')
      .where((s) => (s.attributes['src'] ?? '').isNotEmpty)
      .length;

  /// Whether the page probably builds its content with scripts: a few
  /// words, and script files. A guess, which only says "worth a look".
  bool get probablyNeedsScripts =>
      scriptFiles >= 2 && visibleText.length < 400 && tables.isEmpty;

  /// Whether it's worth running the page's scripts to see more: it loads
  /// script files and either is nearly empty ([probablyNeedsScripts]), has a
  /// table with nothing in it (to be filled in), or says it won't work
  /// without JavaScript. A guess, as that one is; and false when there's
  /// a table with rows, which is what a plain fetch is for.
  bool get wantsScripts {
    if (scriptFiles < 2) return false;
    // Rows already there are what there is to read.
    if (tables.any((t) => t.rows.isNotEmpty)) return false;
    if (probablyNeedsScripts) return true;
    // A table that's there and has no rows to read is one waiting to be filled.
    if (tables.isEmpty && _document.querySelector('table') != null) return true;
    final text = _document.body?.text ?? '';
    return RegExp(
      r'(requires?|needs?|without|enable|disabled)\W+(\w+\W+){0,3}javascript'
      r'|javascript\W+(\w+\W+){0,4}(disabled|required|must be enabled|not work)',
      caseSensitive: false,
    ).hasMatch(text);
  }

  /// Links to data files, by their ending: what a program could read and
  /// the crawler doesn't yet.
  List<PageLink> get dataFileLinks => [
    for (final link in links)
      if (dataFileType(link.url) != null) link,
  ];

  static const _dataTypes = {
    'csv',
    'xls',
    'xlsx',
    'ods',
    'json',
    'xml',
    'kml',
    'kmz',
    'gpx',
    'pdf',
    'txt',
    'zip',
  };

  /// The ending of [url]'s path if it's a data file's, else null.
  static String? dataFileType(Uri url) {
    final path = url.path.toLowerCase();
    final dot = path.lastIndexOf('.');
    if (dot < 0 || dot < path.lastIndexOf('/')) return null;
    final ending = path.substring(dot + 1);
    return _dataTypes.contains(ending) ? ending : null;
  }

  /// Whether the page carries a notice against copying: a restriction
  /// word near a copying word, in the visible text. **A flag for a person
  /// to read, not a finding**: it will catch things that aren't, and miss
  /// ones that are.
  bool get hasCopyingNotice {
    final text = visibleText.toLowerCase();
    return _copyingNotice.hasMatch(text);
  }

  static final _copyingNotice = RegExp(
    r'(not be|may not|must not|prohibit\w*|forbid\w*|not permitted|not allowed|'
    r'without (the )?(express |prior )?(written )?(permission|consent))'
    r'.{0,100}'
    r'(copied|copy|copying|reproduc\w+|republish\w*|redistribut\w+|scrap\w+)',
    dotAll: true,
  );

  /// Links that look like a terms page, for a person to read.
  late final List<PageLink> termsLinks = [
    for (final link in links)
      if (RegExp(
        r'\bterms\b|conditions|legal|copyright|disclaimer|use policy',
        caseSensitive: false,
      ).hasMatch(link.text))
        link,
  ];

  /// Lines of text outside any table that give a frequency and a callsign
  /// -- `W0TEST 146.940 - PL 100  Exampletown` -- which is how many clubs
  /// list their repeaters: structured enough to be data, free-form enough
  /// that no table reader takes it. Counted and sampled by the scan, for
  /// deciding what to do about them.
  late final List<String> frequencyLines = _frequencyLines();

  List<String> _frequencyLines() {
    final lines = <String>[];
    final frequency = RegExp(r'\b\d{2,4}\.\d{2,5}\b');
    final callsign = RegExp(
      r'\b([A-Z]{1,2}\d[A-Z]{1,4}|\d[A-Z]\d[A-Z]{1,3})\b',
    );
    void consider(String text) {
      final line = collapse(text);
      if (line.length < 80 &&
          frequency.hasMatch(line) &&
          callsign.hasMatch(line)) {
        lines.add(line);
      }
    }

    for (final element in _document.querySelectorAll('li, p, pre')) {
      // The innermost only, and nothing inside a table.
      if (element.querySelector('li, p, pre, table') != null) continue;
      var inTable = false;
      for (Element? e = element.parent; e != null; e = e.parent) {
        if (e.localName == 'table') inTable = true;
      }
      if (inTable) continue;
      if (element.localName == 'pre') {
        element.text.split('\n').forEach(consider);
      } else {
        consider(element.text);
      }
    }
    return lines;
  }
}
