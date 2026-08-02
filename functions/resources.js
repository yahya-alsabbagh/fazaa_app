// Layer B — نظام الموارد العادية (حديد، نفط، خردة تقنية، ذهب)
// المرحلة 1: عرض الحقول بالخريطة + الجمع عبر عربة فقط (بلا حصاد بالحضور بعد).
// راجع prompt_resources_final.md لكل الأرقام والمعادلات — كلها تُقرأ من
// config/game_core_config، لا رقم واحد مكتوب هنا مباشرة.

const functions = require("firebase-functions");
const admin = require("firebase-admin");
const h3 = require("h3-js");

// ── التوليد الحتمي لحقول الموارد ────────────────────────────────
// نظير حرفي لـ lib/core/utils/resource_field_generator.dart — أي تعديل هنا
// يجب أن يُطبَّق هناك بالضبط، وإلا رأى العميل حقولاً يرفضها السيرفر.
//
// ⚠️ الحساب مقيَّد عمداً بأعداد صغيرة كي تبقى القيم الوسيطة تحت 2^38 فتعطي
// نفس النتيجة تماماً على dart2js (int = double بدقة 53 بت) وعلى Node.
const HASH_MODULUS = 2147483647; // 2^31 - 1
const HASH_MULTIPLIER = 131;

function deterministicHash(input, salt) {
  let h = salt % HASH_MODULUS;
  for (let i = 0; i < input.length; i++) {
    h = (h * HASH_MULTIPLIER + input.charCodeAt(i)) % HASH_MODULUS;
  }
  return h;
}

// هل تحتوي خلية H3 على حقل مورد؟ densityPercent = احتمال وجوده (0-100).
function hasResourceField(h3IndexHex, densityPercent) {
  if (densityPercent >= 100) return true;
  if (densityPercent <= 0) return false;
  return deterministicHash(h3IndexHex, 7) % 10000 < densityPercent * 100;
}

// نوع المورد — سحب موزون حتمي. الفرز الأبجدي إلزامي لتطابق ترتيب المفاتيح
// بين Dart وJS (اختلاف الترتيب يغيّر نتيجة السحب).
function resourceTypeFor(h3IndexHex, spawnRatio) {
  const types = Object.keys(spawnRatio || {}).sort();
  if (types.length === 0) return "iron";
  const total = types.reduce((sum, t) => sum + (spawnRatio[t] || 0), 0);
  if (total <= 0) return types[0];

  let cursor = (deterministicHash(h3IndexHex, 4099) % 10000) / 10000 * total;
  for (const type of types) {
    cursor -= spawnRatio[type] || 0;
    if (cursor < 0) return type;
  }
  return types[types.length - 1];
}

async function getGameCoreConfig() {
  const snap = await admin.firestore().collection("config").doc("game_core_config").get();
  if (!snap.exists) {
    throw new functions.https.HttpsError("failed-precondition", "game_core_config غير موجود");
  }
  return snap.data();
}

function haversineKm(lat1, lng1, lat2, lng2) {
  const R = 6371;
  const dLat = (lat2 - lat1) * Math.PI / 180;
  const dLng = (lng2 - lng1) * Math.PI / 180;
  const a = Math.sin(dLat / 2) ** 2 +
    Math.cos(lat1 * Math.PI / 180) * Math.cos(lat2 * Math.PI / 180) * Math.sin(dLng / 2) ** 2;
  return R * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

// مفتاح اليوم بتوقيت بغداد (UTC+3 ثابت، لا يوجد توقيت صيفي بالعراق).
function getBaghdadDayKey(date = new Date()) {
  const baghdad = new Date(date.getTime() + 3 * 3600 * 1000);
  return baghdad.toISOString().slice(0, 10); // "YYYY-MM-DD"
}

// حساب الكمية النهائية — نفس السلسلة لكل من الحصاد بالحضور (لاحقاً) والعربة.
// [مضاعف المستوى] × [بونص الموطن المحلي] × [الحصاد الحرج]، والعربة تضرب
// النتيجة بـconvoyValueRatio كخطوة أخيرة منفصلة (وليس جزءاً من هذه الدالة).
function computeHarvestQuantity(config, resourceType, playerLevel, isWithinHomeland) {
  const base = config.resourceBaseQuantity[resourceType];
  const levelMult = 1 + config.levelQuantityMultiplierPerLevel * (playerLevel - 1);
  const homelandMult = isWithinHomeland ? 1 + config.homelandBonusPercent : 1;

  // فرصتان منفصلتان لا تتراكمان (المستند §3): كل فرصة يجب أن تحتفظ باحتمالها
  // الكامل المذكور (10% لـ×2، 2% لـ×3). حساب تراكمي على نفس الرمية الواحدة
  // بترتيب الأندر أولاً يحقق هذا بالضبط: نطاق [0,0.02) = ×3 (2%)، ثم
  // [0.02, 0.12) = ×2 (10% الفعلية)، والباقي عادي — بدل التحقق من
  // `roll < chance1` مباشرة الذي يقلّص فرصة ×2 الفعلية إلى 8% فقط.
  let critMult = 1;
  let critTier = 1;
  const roll = Math.random();
  if (roll < config.criticalHarvest.chance2) {
    critMult = config.criticalHarvest.multiplier2;
    critTier = 3;
  } else if (roll < config.criticalHarvest.chance2 + config.criticalHarvest.chance1) {
    critMult = config.criticalHarvest.multiplier1;
    critTier = 2;
  }

  const quantity = base * levelMult * homelandMult * critMult;
  return { quantity, critTier };
}

// ── sendConvoy ───────────────────────────────────────────────────
exports.sendConvoy = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "يجب تسجيل الدخول");
  }
  const uid = context.auth.uid;
  const { fieldId } = data;
  if (typeof fieldId !== "string" || !fieldId) {
    throw new functions.https.HttpsError("invalid-argument", "معرّف حقل غير صالح");
  }

  const db = admin.firestore();
  const config = await getGameCoreConfig();

  const baseSnap = await db.collection("playerBases").doc(uid).get();
  if (!baseSnap.exists) {
    throw new functions.https.HttpsError("failed-precondition", "يجب بناء قاعدة أولاً");
  }
  const base = baseSnap.data();

  // الحقول مولَّدة حتمياً من فهرس H3 (لا مستندات Firestore) — السيرفر يعيد
  // حساب نفس الدالة بالضبط، فلا يستطيع العميل ادعاء حقل غير موجود ولا
  // انتحال نوع مورد أثمن.
  const densityPercent = Math.max(0, Math.min(100, config.resourceDensityPercent ?? 100));
  if (!hasResourceField(fieldId, densityPercent)) {
    throw new functions.https.HttpsError("not-found", "الحقل غير موجود");
  }
  const resourceType = resourceTypeFor(fieldId, config.resourceSpawnRatio);

  const todayKey = getBaghdadDayKey();
  const counterRef = db.collection("users").doc(uid).collection("dailyCounters").doc(todayKey);
  const counterSnap = await counterRef.get();
  const convoyCount = counterSnap.exists ? (counterSnap.data().convoy?.[resourceType] || 0) : 0;
  if (convoyCount >= config.dailyCapConvoyPerResource) {
    throw new functions.https.HttpsError("resource-exhausted", "بلغت السقف اليومي لعربات هذا المورد");
  }

  const activeConvoys = await db.collection("convoys")
    .where("ownerId", "==", uid)
    .where("status", "==", "enRoute")
    .limit(config.convoyConcurrentLimit + 1)
    .get();
  if (activeConvoys.size >= config.convoyConcurrentLimit) {
    throw new functions.https.HttpsError("resource-exhausted", "لديك عربتان بالطريق بالفعل");
  }

  const [fieldLat, fieldLng] = h3.cellToLatLng(fieldId);
  const distanceKm = haversineKm(base.lat, base.lng, fieldLat, fieldLng) * config.convoyCircuityFactor;
  const oneWayDurationMs = (distanceKm / config.convoySpeedKmh) * 3600 * 1000;
  const now = Date.now();

  const convoyRef = db.collection("convoys").doc();
  await convoyRef.set({
    ownerId: uid,
    fieldId,
    resourceType,
    distanceKm,
    departAt: admin.firestore.Timestamp.fromMillis(now),
    oneWayDurationMs,
    arriveAtFieldAt: admin.firestore.Timestamp.fromMillis(now + oneWayDurationMs),
    returnAt: admin.firestore.Timestamp.fromMillis(now + 2 * oneWayDurationMs),
    status: "enRoute",
    quantity: null,
    critTier: null,
    ambushStatus: "none",
    collectedAt: null,
  });

  await counterRef.set({
    convoy: { [resourceType]: admin.firestore.FieldValue.increment(1) },
  }, { merge: true });

  return {
    convoyId: convoyRef.id,
    arriveAtFieldAt: now + oneWayDurationMs,
    returnAt: now + 2 * oneWayDurationMs,
    distanceKm,
  };
});

// ── collectConvoy ─────────────────────────────────────────────────
exports.collectConvoy = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "يجب تسجيل الدخول");
  }
  const uid = context.auth.uid;
  const { convoyId } = data;
  if (typeof convoyId !== "string" || !convoyId) {
    throw new functions.https.HttpsError("invalid-argument", "معرّف عربة غير صالح");
  }

  const db = admin.firestore();
  const convoyRef = db.collection("convoys").doc(convoyId);
  const convoySnap = await convoyRef.get();
  if (!convoySnap.exists || convoySnap.data().ownerId !== uid) {
    throw new functions.https.HttpsError("not-found", "العربة غير موجودة");
  }
  const convoy = convoySnap.data();
  if (convoy.status !== "enRoute") {
    throw new functions.https.HttpsError("failed-precondition", "تم استلام هذه العربة مسبقاً");
  }
  const returnAtMs = convoy.returnAt.toMillis();
  const now = Date.now();
  if (now < returnAtMs) {
    throw new functions.https.HttpsError("failed-precondition", "العربة لم تصل بعد", {
      remainingMs: returnAtMs - now,
    });
  }

  const config = await getGameCoreConfig();
  const userRef = db.collection("users").doc(uid);
  const [userSnap, baseSnap] = await Promise.all([userRef.get(), db.collection("playerBases").doc(uid).get()]);
  const playerLevel = userSnap.exists ? (userSnap.data().level || 1) : 1;

  let isWithinHomeland = false;
  if (baseSnap.exists) {
    const base = baseSnap.data();
    const [fieldLat, fieldLng] = h3.cellToLatLng(convoy.fieldId);
    const distMeters = haversineKm(base.lat, base.lng, fieldLat, fieldLng) * 1000;
    isWithinHomeland = distMeters <= config.homelandBonusRadiusMeters;
  }

  const { quantity: rawQuantity, critTier } = computeHarvestQuantity(
    config, convoy.resourceType, playerLevel, isWithinHomeland
  );
  const finalQuantity = Math.round(rawQuantity * config.convoyValueRatio);

  const updates = {
    status: "collected",
    quantity: finalQuantity,
    critTier,
    collectedAt: admin.firestore.FieldValue.serverTimestamp(),
  };

  const batch = db.batch();
  batch.update(convoyRef, updates);
  if (convoy.resourceType === "gold") {
    batch.set(userRef, { gold: admin.firestore.FieldValue.increment(finalQuantity) }, { merge: true });
  } else {
    batch.set(userRef, {
      resources: { [convoy.resourceType]: admin.firestore.FieldValue.increment(finalQuantity) },
    }, { merge: true });
  }
  await batch.commit();

  return { quantity: finalQuantity, critTier, resourceType: convoy.resourceType };
});
