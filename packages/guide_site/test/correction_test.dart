import 'package:guide_crawler/guide_crawler.dart' show SourcePolicy;
import 'package:guide_data/guide_data.dart';
import 'package:guide_site/guide_site.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  final policy = SourcePolicy.parse('''
blocked:
  - host: forbidden.example
    why: its terms forbid copying
''');
  final entry = Listing([
    said('a.example.org', tone: const Ctcss(100), inputHz: 146340000),
  ])['w0tst/146.940']!;

  Map<String, List<String>> form(Map<String, Object> fields) => {
    'basis': ['owner'],
    'agree': ['yes'],
    for (final MapEntry(:key, :value) in fields.entries)
      key: value is List<String> ? value : ['$value'],
  };

  group('reading the form', () {
    test('takes only what was filled in', () {
      final result = readCorrection(
        form({'tone': '103.5', 'city': ' Ames ', 'input': ''}),
        entry: entry,
        policy: policy,
      );
      expect(result.errors, isEmpty);
      final c = result.correction!;
      expect(c.callsign, 'W0TST');
      expect(c.outputHz, 146940000);
      expect((c.accessTone! as Ctcss).hz, 103.5);
      expect(c.city, 'Ames');
      expect(c.inputHz, isNull, reason: 'blank is no change');
      expect(c.stated.keys, ['Access tone', 'City']);
    });

    test('refuses a form that changes nothing', () {
      final result = readCorrection(form({}), entry: entry, policy: policy);
      expect(result.errors.keys, ['form']);
    });

    test('needs to know how they know, and their agreement', () {
      final result = readCorrection(
        {
          'tone': ['100'],
        },
        entry: entry,
        policy: policy,
      );
      expect(result.errors.keys, containsAll(['basis', 'agree']));
    });

    test('needs the page when a page is what it rests on', () {
      final result = readCorrection(
        form({'basis': 'page', 'tone': '100'}),
        entry: entry,
        policy: policy,
      );
      expect(result.errors.keys, ['page']);
    });

    test('refuses a page on the block list, a subdomain included', () {
      final result = readCorrection(
        form({
          'basis': 'page',
          'page': 'https://www.forbidden.example/list',
          'tone': '100',
        }),
        entry: entry,
        policy: policy,
      );
      expect(result.errors['page'], contains('its terms forbid copying'));
    });

    test('takes a page that may be read', () {
      final result = readCorrection(
        form({
          'basis': 'page',
          'page': 'https://club.example.org/r',
          'tone': '100',
        }),
        entry: entry,
        policy: policy,
      );
      expect(result.correction!.page, Uri.parse('https://club.example.org/r'));
    });

    test('needs a callsign and an output to add a repeater', () {
      final result = readCorrection(form({}), policy: policy);
      expect(result.errors.keys, containsAll(['callsign', 'output']));
      final added = readCorrection(
        form({'callsign': 'kd0new', 'output': '442.1'}),
        policy: policy,
      );
      expect(added.errors, isEmpty);
      expect(added.correction!.callsign, 'KD0NEW');
      expect(added.correction!.outputHz, 442100000);
    });

    test('takes a callsign for a repeater that had none', () {
      final unnamed = Listing([
        said('a.example.org', callsign: null, grid: 'EN31'),
      ])['_unidentified/en31/146.940']!;
      final result = readCorrection(
        form({'callsign': 'W0NEW'}),
        entry: unnamed,
        policy: policy,
      );
      expect(result.errors, isEmpty);
      expect(result.correction!.callsign, 'W0NEW');
    });

    test('says what is wrong with each field', () {
      final result = readCorrection(
        form({
          'tone': 'loud',
          'input': '9999',
          'country': 'USA',
          'status': 'exploded',
          'mode': ['fm', 'smoke'],
          'city': 'x' * 81,
          'region': 'two\nlines',
        }),
        entry: entry,
        policy: policy,
      );
      expect(
        result.errors.keys,
        containsAll([
          'tone',
          'input',
          'country',
          'status',
          'mode',
          'city',
          'region',
        ]),
      );
    });

    test('keeps the note to its limit', () {
      final result = readCorrection(
        form({'tone': '100', 'note': 'n' * (maxNote + 1)}),
        entry: entry,
        policy: policy,
      );
      expect(result.errors.keys, ['note']);
    });
  });

  group('frequencies', () {
    test('in megahertz, with no floating point', () {
      expect(parseMegahertz('146.94'), 146940000);
      expect(parseMegahertz('927.1375'), 927137500);
      expect(parseMegahertz('444 MHz'), 444000000);
      expect(() => parseMegahertz('14.2'), throwsFormatException);
      expect(() => parseMegahertz('146,94'), throwsFormatException);
    });

    test('an input as a frequency or an offset', () {
      expect(parseInput('146.34', outputHz: 146940000), 146340000);
      expect(parseInput('-0.6', outputHz: 146940000), 146340000);
      expect(parseInput('+5', outputHz: 442100000), 447100000);
      expect(
        () => parseInput('-x', outputHz: 146940000),
        throwsFormatException,
      );
    });
  });

  group('tones', () {
    test('as people write them', () {
      expect(parseTone('none'), isA<NoTone>());
      expect((parseTone('100') as Ctcss).hz, 100.0);
      expect((parseTone('PL 141.3') as Ctcss).hz, 141.3);
      expect((parseTone('88.5 Hz') as Ctcss).hz, 88.5);
      expect((parseTone('D023') as Dcs).code, 23);
      expect((parseTone('023 DCS') as Dcs).code, 23);
      expect((parseTone('dcs 754') as Dcs).code, 754);
    });

    test('refuses what is not one', () {
      expect(() => parseTone('D089'), throwsFormatException);
      expect(() => parseTone('30'), throwsFormatException);
      expect(() => parseTone('loud'), throwsFormatException);
    });
  });

  group('applying a correction', () {
    final pr = Evidence(
      url: Uri.parse('https://github.com/example/data/pull/7'),
      retrievedAt: read,
      how: EvidenceHow.submitted,
    );

    test('makes the community source, its evidence the pull request', () {
      final c = readCorrection(
        form({'tone': '103.5', 'city': 'Ames'}),
        entry: entry,
        policy: policy,
      ).correction!;
      final facts = c.apply(null, pr);
      expect(facts.source, communitySource);
      expect(facts.relativePath, 'w0tst/146.940/community.yaml');
      expect(facts.pages.single.how, EvidenceHow.submitted);
      expect(facts.location!.city, 'Ames');
      final yaml = facts.toYaml();
      expect(SourceFacts.fromYaml(yaml).toYaml(), yaml);
    });

    test('keeps what an earlier correction said, and its evidence', () {
      final earlier = said(
        communitySource,
        owner: 'Ames Radio Club',
        location: const Location(region: 'IA'),
        how: EvidenceHow.submitted,
      );
      final c = readCorrection(
        form({'city': 'Ames'}),
        entry: entry,
        policy: policy,
      ).correction!;
      final facts = c.apply(earlier, pr);
      expect(facts.owner, 'Ames Radio Club');
      expect(facts.location!.region, 'IA');
      expect(facts.location!.city, 'Ames');
      expect(facts.pages, hasLength(2));
    });

    test('files a repeater given its callsign under it', () {
      final unnamed = Listing([
        said('a.example.org', callsign: null, grid: 'EN31'),
      ])['_unidentified/en31/146.940']!;
      final c = readCorrection(
        form({'callsign': 'W0NEW'}),
        entry: unnamed,
        policy: policy,
      ).correction!;
      expect(c.apply(null, pr).relativePath, 'w0new/146.940/community.yaml');
    });
  });
}
