// Geohash لتقسيم الخريطة لمربعات: كل قاعدة تنحفظ ويّه `gh5` (دقة 5، مربع
// تقريباً 4.9 × 4.9 كم بالعراق)، والخريطة تقرا القواعد بمربع الكاميرا و8
// مربعات حوله بس. نظيره بالسيرفر: functions/geo.js (لازم يتطابقون).

const String _base32 = '0123456789bcdefghjkmnpqrstuvwxyz';
const int kGeohashPrecision = 5;

String encodeGeohash(double lat, double lng, [int precision = kGeohashPrecision]) {
  var latMin = -90.0, latMax = 90.0, lngMin = -180.0, lngMax = 180.0;
  final hash = StringBuffer();
  var bit = 0, ch = 0, even = true, length = 0;
  while (length < precision) {
    if (even) {
      final mid = (lngMin + lngMax) / 2;
      if (lng >= mid) {
        ch = (ch << 1) | 1;
        lngMin = mid;
      } else {
        ch <<= 1;
        lngMax = mid;
      }
    } else {
      final mid = (latMin + latMax) / 2;
      if (lat >= mid) {
        ch = (ch << 1) | 1;
        latMin = mid;
      } else {
        ch <<= 1;
        latMax = mid;
      }
    }
    even = !even;
    if (++bit == 5) {
      hash.write(_base32[ch]);
      length++;
      bit = 0;
      ch = 0;
    }
  }
  return hash.toString();
}

/// المربع اللي بيه النقطة و8 مربعات حوله، مرتبة وبلا تكرار.
List<String> geohashNeighborhood(double lat, double lng, [int precision = kGeohashPrecision]) {
  final lngBits = (precision * 5 / 2).ceil();
  final latBits = (precision * 5 / 2).floor();
  final dLng = 360 / (1 << lngBits);
  final dLat = 180 / (1 << latBits);
  final cells = <String>{};
  for (final i in const [-1, 0, 1]) {
    for (final j in const [-1, 0, 1]) {
      final la = (lat + i * dLat).clamp(-89.999, 89.999).toDouble();
      var ln = lng + j * dLng;
      if (ln >= 180) ln -= 360;
      if (ln < -180) ln += 360;
      cells.add(encodeGeohash(la, ln, precision));
    }
  }
  return cells.toList()..sort();
}
