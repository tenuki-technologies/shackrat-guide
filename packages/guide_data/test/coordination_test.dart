import 'package:guide_data/guide_data.dart';
import 'package:test/test.dart';

SourceFacts _facts({Coordination? coordination}) => SourceFacts(
  source: 'club.example.org',
  callsign: 'W0TEST',
  outputHz: 146940000,
  coordination: coordination,
  pages: [
    Evidence(
      url: Uri.parse('https://club.example.org/list'),
      retrievedAt: DateTime.utc(2026, 10, 11),
    ),
  ],
);

void main() {
  test('is what the source says, and read back as written', () {
    final facts = _facts(
      coordination: const Coordination(expired: true, yearsExpired: 14.67),
    );
    final back = SourceFacts.fromYaml(facts.toYaml());
    expect(back.coordination!.expired, isTrue);
    expect(back.coordination!.yearsExpired, 14.67);
    expect(back.coordination!.expiresOn, isNull);
    expect(back.toYaml(), facts.toYaml());
    expect(
      facts.toYaml(),
      contains('coordination: {"expired":true,"yearsExpired":14.67}'),
    );
  });

  test(
    'can be a date, and a date alone says nothing about whether it has passed',
    () {
      final facts = _facts(
        coordination: Coordination(expiresOn: DateTime.utc(2027, 3, 1)),
      );
      final back = SourceFacts.fromYaml(facts.toYaml()).coordination!;
      expect(back.expiresOn, DateTime.utc(2027, 3, 1));
      expect(back.expired, isNull, reason: 'the source didn\'t say');
      expect(facts.toYaml(), contains('"expiresOn":"2027-03-01"'));
    },
  );

  test('is left out where the source says nothing of it', () {
    final facts = _facts();
    expect(facts.toYaml(), isNot(contains('coordination')));
    expect(SourceFacts.fromYaml(facts.toYaml()).coordination, isNull);
  });

  test('is refused when it says nothing, or says something impossible', () {
    for (final bad in [
      {},
      {'expired': 'yes'},
      {'yearsExpired': -1},
      {'yearsExpired': 'long'},
      {'expiresOn': 'soon'},
    ]) {
      expect(
        () => Coordination.fromJson(Map<String, dynamic>.from(bad)),
        throwsFormatException,
        reason: '$bad',
      );
    }
  });
}
