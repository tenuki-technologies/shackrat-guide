import 'package:guide_data/guide_data.dart';
import 'package:test/test.dart';

void main() {
  final url = Uri.parse('https://club.example.org/repeaters');
  final when = DateTime.utc(2026, 10, 12, 18);

  test('a page the crawler fetched says nothing of how, as before', () {
    final json = Evidence(url: url, retrievedAt: when).toJson();
    expect(json.keys, ['url', 'retrievedAt']);
    expect(Evidence.fromJson(json).how, EvidenceHow.fetched);
    expect(Evidence.fromJson(json).sha256, isNull);
  });

  test('a page a person copied says so, and what was copied', () {
    final evidence = Evidence(
      url: url,
      retrievedAt: when,
      how: EvidenceHow.copied,
      sha256: 'ab12',
    );
    final json = evidence.toJson();
    expect(json['how'], 'copied');
    expect(json['sha256'], 'ab12');

    final back = Evidence.fromJson(json);
    expect(back.how, EvidenceHow.copied);
    expect(back.sha256, 'ab12');
  });

  test('a correction a person made says so, and names its pull request', () {
    final pr = Uri.parse('https://github.com/example/data/pull/7');
    final json = Evidence(
      url: pr,
      retrievedAt: when,
      how: EvidenceHow.submitted,
    ).toJson();
    expect(json, {
      'url': '$pr',
      'retrievedAt': '2026-10-12T18:00:00.000Z',
      'how': 'submitted',
    });
    expect(Evidence.fromJson(json).how, EvidenceHow.submitted);
  });

  test('refuses a how it does not know', () {
    expect(
      () => Evidence.fromJson({
        'url': '$url',
        'retrievedAt': when.toIso8601String(),
        'how': 'stolen',
      }),
      throwsFormatException,
    );
  });

  test('is carried by the facts a source made', () {
    final facts = SourceFacts(
      source: 'club.example.org',
      callsign: 'W0TST',
      outputHz: 146940000,
      pages: [Evidence(url: url, retrievedAt: when, how: EvidenceHow.copied)],
    );
    final back = SourceFacts.fromYaml(facts.toYaml());
    expect(back.pages.single.how, EvidenceHow.copied);
  });
}
