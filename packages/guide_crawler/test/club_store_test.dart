import 'dart:io';

import 'package:guide_crawler/guide_crawler.dart';
import 'package:test/test.dart';

Club _club(
  String call, {
  String via = 'address-guess',
  String host = 'club.example.org',
}) => Club(
  name: 'Club $call',
  callsign: call,
  website: Uri.parse('https://$host/'),
  city: 'Exampletown',
  region: 'OH',
  country: 'US',
  found: Found(via: via, on: DateTime.utc(2026, 10, 12), detail: 'a "detail"'),
);

void main() {
  late Directory dir;
  late ClubTree tree;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('club_tree');
    tree = ClubTree(Directory('${dir.path}/clubs'));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('keeps a club in a file of its own, by callsign and site', () {
    expect(tree.add(_club('W0TST')), isTrue);

    final file = File('${dir.path}/clubs/W0TST/club.example.org.yaml');
    expect(file.existsSync(), isTrue);
    final back = parseClub(file.readAsStringSync());
    expect(back.callsign, 'W0TST');
    expect(back.website, Uri.parse('https://club.example.org/'));
    expect(back.city, 'Exampletown');
    expect(back.found.via, 'address-guess');
    expect(back.found.detail, 'a "detail"');
  });

  test('keeps more than one website for a club, and all of them', () {
    tree.add(_club('W0TST', via: 'owner', host: 'one.example.org'));
    tree.add(_club('W0TST', host: 'two.example.net'));

    final sites = [for (final c in tree.readAll()) c.website.host];
    expect(sites, ['one.example.org', 'two.example.net']);
    expect(tree.callsigns, {'W0TST'});
  });

  test('leaves a site already kept as it was found', () {
    tree.add(_club('W0TST', via: 'owner'));
    expect(tree.add(_club('W0TST')), isFalse);
    expect(tree.readAll().single.found.via, 'owner');
  });

  test('treats www. and the bare name as one site', () {
    tree.add(_club('W0TST', host: 'www.club.example.org'));
    expect(tree.add(_club('W0TST')), isFalse);
    expect(tree.readAll(), hasLength(1));
    expect(
      ClubTree.key('w0tst', Uri.parse('http://www.Club.Example.org/page')),
      'W0TST club.example.org',
    );
  });

  test('asks by callsign and site, which is how a finder knows it has one', () {
    tree.add(_club('W0TST'));
    expect(tree.keys, {'W0TST club.example.org'});
    expect(tree.has(_club('W0TST')), isTrue);
    expect(tree.has(_club('W0TST', host: 'other.example.org')), isFalse);
  });

  test("two finders add different clubs and neither loses the other's", () {
    final a = ClubTree(tree.root);
    final b = ClubTree(tree.root);
    a.add(_club('W0TSA'));
    b.add(_club('W0TSB', via: 'owner'));
    a.add(_club('W0TSC'));

    expect(
      [for (final c in tree.readAll()) c.callsign],
      ['W0TSA', 'W0TSB', 'W0TSC'],
    );
  });

  test('is read in order of callsign, then site', () {
    tree.add(_club('W0TSC'));
    tree.add(_club('W0TSA', host: 'b.example.org'));
    tree.add(_club('W0TSA', host: 'a.example.org'));
    expect(
      [for (final c in tree.readAll()) '${c.callsign} ${c.website.host}'],
      ['W0TSA a.example.org', 'W0TSA b.example.org', 'W0TSC club.example.org'],
    );
  });

  test('leaves no half-written file', () {
    tree.add(_club('W0TST'));
    final stray = Directory(
      '${dir.path}/clubs/W0TST',
    ).listSync().where((e) => e.path.endsWith('.part'));
    expect(stray, isEmpty);
  });

  test('says which file is wrong, or in the wrong place', () {
    tree.add(_club('W0TST'));
    File(
      '${dir.path}/clubs/W0TST/club.example.org.yaml',
    ).writeAsStringSync('name: "Half a club"\n');
    expect(
      tree.readAll,
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('club.example.org.yaml'),
        ),
      ),
    );

    // A good file under the wrong callsign.
    File(
      '${dir.path}/clubs/W0TST/club.example.org.yaml',
    ).writeAsStringSync(encodeClub(_club('W0TSB')));
    expect(
      tree.readAll,
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('says it is W0TSB'),
        ),
      ),
    );
  });

  test('has nothing where nothing has been kept', () {
    expect(ClubTree(Directory('${dir.path}/none')).readAll(), isEmpty);
  });

  group('the log of callsigns tried', () {
    test('remembers across runs, one a line', () {
      final log = File('${dir.path}/tried.txt');
      CallsignLog(log)
        ..add('W0TST')
        ..add('W0TST')
        ..add('W0TSB');
      expect(log.readAsLinesSync(), ['W0TST', 'W0TSB']);
      expect(CallsignLog(log).seen, {'W0TST', 'W0TSB'});
    });
  });
}
