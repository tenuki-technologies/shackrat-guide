import 'package:guide_crawler/guide_crawler.dart';
import 'package:test/test.dart';

int? _std(String mhz, {int? sign}) {
  final out = parseMegahertz(mhz)!.hz;
  return standardOffsetHz(out, sign: sign);
}

void main() {
  group('the standard offset, with no sign given', () {
    test('on 2 m, 600 kHz in the band plan direction', () {
      expect(_std('146.940'), -600000);
      expect(_std('147.015'), 600000);
      expect(_std('145.230'), -600000);
      expect(_std('146.220'), 600000);
      expect(_std('147.660'), -600000);
    });

    test('on 2 m, none where the plan has no repeaters', () {
      expect(_std('146.500'), isNull);
      expect(_std('145.700'), isNull);
      expect(_std('144.200'), isNull);
    });

    test('on 70 cm, 5 MHz, up from the low outputs and down from the high', () {
      expect(_std('442.100'), 5000000);
      expect(_std('444.800'), 5000000);
      expect(_std('449.000'), -5000000);
      expect(_std('446.000'), isNull);
    });

    test('on 1.25 m, 6 m, 10 m and 23 cm', () {
      expect(_std('224.320'), -1600000);
      expect(_std('29.680'), -100000);
      expect(_std('52.640'), -500000);
      expect(_std('53.150'), -1700000);
      expect(_std('1286.000'), -12000000);
    });

    test('nowhere it is not known', () {
      expect(_std('927.100'), isNull, reason: '33 cm is left alone');
      expect(standardOffsetHz(7100000), isNull);
      expect(_std('50.100'), isNull);
      expect(_std('1296.100'), isNull);
    });
  });

  group('the standard offset, with a sign given', () {
    test('is the size for the band, in the direction said', () {
      expect(_std('146.940', sign: -1), -600000);
      expect(_std('146.940', sign: 1), 600000, reason: 'the source said it');
      expect(_std('444.100', sign: 1), 5000000);
      expect(_std('145.270', sign: -1), -600000);
    });

    test('where the plan has no direction, the sign is enough', () {
      expect(_std('146.500', sign: 1), 600000);
      expect(_std('446.000', sign: -1), -5000000);
    });

    test('is still nothing where the band has no standard', () {
      expect(_std('927.100', sign: -1), isNull);
    });
  });

  test('what a row says beats what another let us assume', () {
    RepeaterRow row({int? input, bool assumed = false}) =>
        RepeaterRow(callsign: 'W0TST', outputHz: 146940000)
          ..inputHz = input
          ..inputAssumed = assumed;

    final assumed = row(input: 146340000, assumed: true);
    assumed.fillFrom(row(input: 146400000));
    expect(assumed.inputHz, 146400000);
    expect(assumed.inputAssumed, isFalse);

    final said = row(input: 146400000);
    said.fillFrom(row(input: 146340000, assumed: true));
    expect(said.inputHz, 146400000, reason: 'what is said stays');
    expect(said.inputAssumed, isFalse);

    final none = row();
    none.fillFrom(row(input: 146340000, assumed: true));
    expect(none.inputHz, 146340000);
    expect(none.inputAssumed, isTrue);
  });
}
