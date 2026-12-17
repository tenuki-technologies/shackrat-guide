import 'dart:async';
import 'dart:io';

import 'package:guide_crawler/guide_crawler.dart';
import 'package:guide_data/facts_tree.dart';
import 'package:test/test.dart';

/// Two coordinator sites, A and B, each with one small repeater table, and a
/// seed that links to both. B can be made to hold its home page back, so a
/// test can look at the disk while the scan is part way.
class _Site {
  _Site(this.server, this.table) {
    server.listen((request) async {
      log.add(request.uri.path);
      final response = request.response;
      if (request.uri.path == '/') {
        await hold?.future;
        response.headers.contentType = ContentType.html;
        response.write('<html><body>$table</body></html>');
      } else {
        response.statusCode = 404;
      }
      response.close();
    });
  }

  final HttpServer server;
  final String table;
  final log = <String>[];

  /// While set and not complete, the home page waits.
  Completer<void>? hold;
  Completer<void> asked = Completer<void>();

  String url(String host) => 'http://$host:${server.port}/';
}

String _table(String call, String frequency) =>
    '<table><tr><th>Call</th><th>Output</th><th>Offset</th><th>PL</th></tr>'
    '<tr><td>$call</td><td>$frequency</td><td>-0.6</td><td>100.0</td></tr></table>';

void main() {
  late Directory out;
  late HttpServer seedServer;
  late _Site a, b;
  late Fetcher fetcher;

  setUp(() async {
    out = Directory.systemTemp.createTempSync('scan_resume_test');
    seedServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    a = _Site(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      _table('W0AAA', '146.940'),
    );
    b = _Site(
      await HttpServer.bind(InternetAddress('127.0.0.2'), 0),
      _table('W0BBB', '147.000'),
    );
    seedServer.listen((request) {
      final response = request.response;
      response.headers.contentType = ContentType.html;
      response.write(
        '<ul><li id="x">Somewhere<ul>'
        '<li><a href="${a.url('localhost')}">Example Repeater Council</a></li>'
        '<li><a href="${b.url('127.0.0.2')}">Sample Repeater Association</a></li>'
        '</ul></li></ul>',
      );
      response.close();
    });
    fetcher = Fetcher(
      policy: const SourcePolicy(blocked: []),
      minDelay: Duration.zero,
    );
  });

  tearDown(() async {
    fetcher.close();
    for (final s in [a, b]) {
      await s.server.close(force: true);
    }
    await seedServer.close(force: true);
    out.deleteSync(recursive: true);
  });

  Future<ScanReport> scan({
    int maxCoordinators = 5,
    Duration? skipFreshWithin,
  }) => scanTo(
    out,
    fetcher: fetcher,
    options: ScanOptions(
      seed: Uri.parse('http://127.0.0.1:${seedServer.port}/'),
      maxCoordinators: maxCoordinators,
      maxPagesPerSite: 2,
      skipFreshWithin: skipFreshWithin,
    ),
  );

  FactsTree tree() => FactsTree(Directory('${out.path}/facts'));

  test('writes a site\'s facts when it is done, not at the end', () async {
    final release = Completer<void>();
    b.hold = release;
    // B is asked for its home page only once A has been dealt with.
    final seenB = Completer<void>();
    final watching = Timer.periodic(const Duration(milliseconds: 10), (t) {
      if (b.log.contains('/') && !seenB.isCompleted) seenB.complete();
    });
    final scanning = scan();
    await seenB.future.timeout(const Duration(seconds: 10));
    watching.cancel();

    // Part way: A's facts, and what else a scan keeps, are already on disk.
    expect(tree().readAll().map((f) => f.callsign), ['W0AAA']);
    expect(File('${out.path}/coordinators.yaml').existsSync(), isTrue);
    expect(File('${out.path}/uncaptured.yaml').existsSync(), isTrue);
    expect(
      File('${out.path}/coordinators.yaml').readAsStringSync(),
      contains('Sample Repeater Association'),
      reason: 'the coordinators are known from the seed on',
    );

    release.complete();
    final report = await scanning;
    expect(tree().readAll().map((f) => f.callsign).toSet(), {'W0AAA', 'W0BBB'});
    expect(report.repeaterCount, 2);
    expect(report.withBoth, 2);
  });

  test(
    'has what it found of a site on disk if it is cut off after it',
    () async {
      // The first run does only the first site: as if stopped there.
      await scan(maxCoordinators: 1);
      expect(tree().readAll().map((f) => f.callsign), ['W0AAA']);
    },
  );

  test('resumes: a site read recently is skipped, the rest are done', () async {
    await scan(maxCoordinators: 1);
    final before = a.log.length;
    final report = await scan(skipFreshWithin: const Duration(hours: 1));
    expect(report.fresh, ['localhost']);
    expect(report.visited, ['127.0.0.2']);
    expect(a.log.length, before, reason: 'A was not asked again');
    expect(b.log, contains('/'));
    expect(tree().readAll().map((f) => f.callsign).toSet(), {'W0AAA', 'W0BBB'});
  });

  test('visits everything when nothing was read recently enough', () async {
    await scan();
    final before = (a.log.length, b.log.length);
    final report = await scan(skipFreshWithin: Duration.zero);
    expect(report.fresh, isEmpty);
    expect(a.log.length, greaterThan(before.$1));
    expect(b.log.length, greaterThan(before.$2));
  });

  test('visits everything when it is not told to skip', () async {
    await scan();
    final before = a.log.length;
    final report = await scan();
    expect(report.fresh, isEmpty);
    expect(a.log.length, greaterThan(before));
  });

  test(
    'is not stopped by a damaged file when it decides what is fresh',
    () async {
      await scan(maxCoordinators: 1);
      File('${out.path}/facts/zz/not-a-fact.yaml')
        ..createSync(recursive: true)
        ..writeAsStringSync('not: [a fact');
      File(
        '${out.path}/facts/w0aaa/146.940/localhost.yaml',
      ).writeAsStringSync('source: "localhost"\n');
      // A's own file is damaged now, so A isn't known to be fresh; B is done.
      final report = await scan(skipFreshWithin: const Duration(hours: 1));
      expect(report.fresh, isEmpty);
    },
  );
}
