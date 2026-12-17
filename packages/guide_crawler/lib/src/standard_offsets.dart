/// The offset a repeater on [outputHz] almost certainly has, in hertz, signed
/// as input minus output (so `-600000` is the usual 2 m repeater below its
/// output); null where there isn't one to assume.
///
/// Hams write only `+` or `-` for a repeater with its band's usual offset,
/// and nothing at all for many: **the convention is that a repeater without
/// an offset given has the standard one**. [sign] is the `+` or `-` (1 or
/// -1) if the source gave one: then only the size is assumed, from the band
/// -- and a sign that disagrees with the band plan is believed, because the
/// source said it. Without one, the direction is the band plan's too, for
/// the parts of a band where the plan has one.
///
/// From the US band plan as the ARRL Handbook gives it (Table 18.1, in
/// docs/ARRL Handbook, chapter 18), and read on the parts of a band where
/// the plan puts repeater outputs:
///
/// - 29.5 to 29.7 MHz: 100 kHz down;
/// - 52 to 53 MHz: 500 kHz down, and 53 to 54 MHz 1.7 MHz down. The
///   Handbook says 6 m offsets **vary by region**: the split at 53 MHz is
///   from the band plan's, and a source in a region that does otherwise is
///   wrong here (which is why every one assumed is marked);
/// - 144 to 148 MHz: 600 kHz, up at 146.0 to 146.4 and 147.0 to 147.4, down
///   at 144.5 to 145.5, 146.6 to 147.0 and 147.6 to 148.0; and none at
///   145.5 to 146.0 or 146.4 to 146.6, which the plan doesn't give repeaters;
/// - 222 to 225 MHz: 1.6 MHz down;
/// - 440 to 450 MHz: 5 MHz, up for outputs below 445 and down above 447;
/// - 1282 to 1288 MHz: 12 MHz down.
///
/// The 33 cm band (902 to 928 MHz) isn't here: the Handbook's table doesn't
/// make it clear, and nothing is assumed rather than the wrong figure.
int? standardOffsetHz(int outputHz, {int? sign}) {
  const mhz = 1000000;
  const khz = 1000;

  /// [size] with [sign] if the source gave one, else with [direction] if the
  /// plan has one for this part of the band.
  int? pick(int size, int? direction) {
    final s = sign ?? direction;
    return s == null ? null : s * size;
  }

  bool within(num low, num high) =>
      outputHz >= low * mhz && outputHz < high * mhz;

  if (within(29.5, 29.7)) return pick(100 * khz, -1);
  if (within(52, 53)) return pick(500 * khz, -1);
  if (within(53, 54)) return pick(1700 * khz, -1);
  if (within(144, 148)) {
    final direction =
        within(144.5, 145.5) || within(146.6, 147.0) || within(147.6, 148.0)
        ? -1
        : within(146.0, 146.4) || within(147.0, 147.4)
        ? 1
        : null;
    return pick(600 * khz, direction);
  }
  if (within(222, 225)) return pick(1600 * khz, -1);
  if (within(440, 450)) {
    final direction = outputHz < 445 * mhz
        ? 1
        : outputHz >= 447 * mhz
        ? -1
        : null;
    return pick(5 * mhz, direction);
  }
  if (within(1282, 1288)) return pick(12 * mhz, -1);
  return null;
}
