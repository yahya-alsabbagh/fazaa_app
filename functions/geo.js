// Geohash لتقسيم الخريطة لمربعات، حتى كل لاعب يقرا القواعد القريبة منه بس
// بدل قواعد العالم كلها. كل قاعدة تنحفظ ويّه `gh5` (geohash بدقة 5، مربع
// تقريباً 4.9 × 4.9 كم بالعراق). العميل يقرا المربع اللي بيه الكاميرا و8
// مربعات حوله. نظيره بالعميل: lib/core/utils/geohash.dart (لازم يتطابقون).

const BASE32 = "0123456789bcdefghjkmnpqrstuvwxyz";
const GEOHASH_PRECISION = 5;

function encodeGeohash(lat, lng, precision = GEOHASH_PRECISION) {
  let latMin = -90, latMax = 90, lngMin = -180, lngMax = 180;
  let hash = "";
  let bit = 0, ch = 0, even = true;
  while (hash.length < precision) {
    if (even) {
      const mid = (lngMin + lngMax) / 2;
      if (lng >= mid) { ch = (ch << 1) | 1; lngMin = mid; } else { ch <<= 1; lngMax = mid; }
    } else {
      const mid = (latMin + latMax) / 2;
      if (lat >= mid) { ch = (ch << 1) | 1; latMin = mid; } else { ch <<= 1; latMax = mid; }
    }
    even = !even;
    if (++bit === 5) { hash += BASE32[ch]; bit = 0; ch = 0; }
  }
  return hash;
}

/** المربع اللي بيه النقطة و8 مربعات حوله (بلا تكرار). */
function geohashNeighborhood(lat, lng, precision = GEOHASH_PRECISION) {
  const lngBits = Math.ceil((precision * 5) / 2);
  const latBits = Math.floor((precision * 5) / 2);
  const dLng = 360 / Math.pow(2, lngBits);
  const dLat = 180 / Math.pow(2, latBits);
  const cells = new Set();
  for (const i of [-1, 0, 1]) {
    for (const j of [-1, 0, 1]) {
      const la = Math.max(-89.999, Math.min(89.999, lat + i * dLat));
      let ln = lng + j * dLng;
      if (ln >= 180) ln -= 360;
      if (ln < -180) ln += 360;
      cells.add(encodeGeohash(la, ln, precision));
    }
  }
  return [...cells];
}

/** المسافة بالأمتار بين نقطتين (Haversine). */
function distanceMeters(lat1, lng1, lat2, lng2) {
  const R = 6371000;
  const toRad = (d) => (d * Math.PI) / 180;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a = Math.sin(dLat / 2) ** 2 + Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.sqrt(a));
}

module.exports = { GEOHASH_PRECISION, encodeGeohash, geohashNeighborhood, distanceMeters };
