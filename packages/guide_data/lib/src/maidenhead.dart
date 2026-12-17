/// The Maidenhead locator of a place, to [pairs] pairs: `FM18` at two
/// pairs (a square, 2° of longitude by 1° of latitude), `FM18lh` at three.
/// The first pair is letters A to R (20° by 10° fields), the second digits
/// (2° by 1° squares), the third letters a to x (5' by 2.5' subsquares).
///
/// [latitude] and [longitude] are decimal degrees, WGS 84; the poles and
/// the antimeridian fall in the last field rather than past it.
String maidenhead(double latitude, double longitude, {int pairs = 2}) {
  if (pairs < 1 || pairs > 3) {
    throw ArgumentError.value(pairs, 'pairs', 'is 1, 2 or 3');
  }
  if (latitude.isNaN ||
      longitude.isNaN ||
      latitude < -90 ||
      latitude > 90 ||
      longitude < -180 ||
      longitude > 180) {
    throw ArgumentError('no such place: $latitude, $longitude');
  }
  // Measured from the south pole and the antimeridian, kept just inside
  // the last field at the far edges.
  var lon = (longitude + 180).clamp(0, 360 - 1e-9);
  var lat = (latitude + 90).clamp(0, 180 - 1e-9);
  final out = StringBuffer();
  String letter(int base, num value) =>
      String.fromCharCode(base + value.floor());

  out
    ..write(letter(0x41, lon / 20))
    ..write(letter(0x41, lat / 10));
  lon %= 20;
  lat %= 10;
  if (pairs >= 2) {
    out
      ..write((lon / 2).floor())
      ..write(lat.floor());
    lon %= 2;
    lat %= 1;
  }
  if (pairs >= 3) {
    out
      ..write(letter(0x61, lon * 12))
      ..write(letter(0x61, lat * 24));
  }
  return out.toString();
}

/// Whether [text] is a four-character locator, a square, as the facts tree
/// files a repeater it has no callsign for: `FM18`.
bool isGridSquare(String text) => RegExp(r'^[A-R]{2}[0-9]{2}$').hasMatch(text);
