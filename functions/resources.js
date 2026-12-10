// Layer B — نظام الموارد العادية (حديد، نفط، خردة تقنية، ذهب)
// المرحلة 1: عرض الحقول بالخريطة + الجمع عبر عربة فقط (بلا حصاد بالحضور بعد).
// راجع docs/prompt_resources_final.md لكل الأرقام والمعادلات — كلها تُقرأ من
// config/game_core_config، لا رقم واحد مكتوب هنا مباشرة.

const functions = require("firebase-functions");
const { gameCall } = require("./region");
const admin = require("firebase-admin");
const h3 = require("h3-js");
const { isGuest, guestLimit, REGISTER_HINT } = require("./guest");
const { requireConfig } = require("./game_rules");

function extraSlotsLabel(n) {
  return n === 1 ? "عربة إضافية" : n === 2 ? "عربتين إضافيتين" : `${n} عربات إضافية`;
}

// ── التوليد الحتمي لحقول الموارد ────────────────────────────────
// نظير حرفي لـ lib/core/utils/resource_field_generator.dart — أي تعديل هنا
// يجب أن يُطبَّق هناك بالضبط، وإلا رأى العميل حقولاً يرفضها السيرفر.
//
// ⚠️ الحساب مقيَّد عمداً بأعداد صغيرة كي تبقى القيم الوسيطة تحت 2^38 فتعطي
// نفس النتيجة تماماً على dart2js (int = double بدقة 53 بت) وعلى Node.
const H3_RESOLUTION = 9; // دقة حقول الموارد المعتمدة (CLAUDE.md §9.3)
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
// النتيجة بمعامل حمولة خيار المدة كخطوة أخيرة منفصلة (وليس جزءاً من هذه الدالة).
// مضاعف الحصاد يكبر مع مستوى مركز القيادة: `harvestLevelGrowth`^(المستوى − 1).
function harvestLevelMultiplier(config, hqLevel) {
  return Math.pow(requireConfig(config.harvestLevelGrowth, "harvestLevelGrowth"), Math.max(0, hqLevel - 1));
}

function computeHarvestQuantity(config, resourceType, hqLevel, isWithinHomeland) {
  const base = config.resourceBaseQuantity[resourceType];
  const levelMult = harvestLevelMultiplier(config, hqLevel);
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
exports.sendConvoy = gameCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "يجب تسجيل الدخول");
  }
  const uid = context.auth.uid;
  const { fieldId } = data;
  const optionIndex = data?.option ?? 0;
  // التحقق من أن الفهرس خلية H3 حقيقية بالدقة المعتمدة **قبل** أي استخدام:
  // h3.cellToLatLng لا يرمي خطأً على مدخل فاسد بل يرجع [0,0]، فكان معرّف
  // مختلَق ينتج عربة "لخليج غينيا" على بعد آلاف الكيلومترات بزمن سفر بأيام.
  if (typeof fieldId !== "string" || !fieldId ||
      !h3.isValidCell(fieldId) || h3.getResolution(fieldId) !== H3_RESOLUTION) {
    throw new functions.https.HttpsError("invalid-argument", "معرّف حقل غير صالح");
  }

  const db = admin.firestore();

  // إعداد اللعبة ووثيقة القاعدة قراءتان مستقلتان تماماً — تُنفَّذان بالتوازي
  // بدل التسلسل لتقليل زمن الانتظار قبل انطلاق العربة فعلياً (بلا أي تغيير
  // بعدد القراءات نفسها، فلا كلفة إضافية بالفوترة).
  const [config, baseSnap, userSnap] = await Promise.all([
    getGameCoreConfig(),
    db.collection("playerBases").doc(uid).get(),
    db.collection("users").doc(uid).get(),
  ]);
  if (!baseSnap.exists) {
    throw new functions.https.HttpsError("failed-precondition", "يجب بناء قاعدة أولاً");
  }
  const base = baseSnap.data();
  // حد العربات المتزامنة = المجانية للجميع + الإضافية المشتراة بالعرض الخاص
  // (`users/{uid}.extraConvoySlots`، يكتبها السيرفر أو الإدارة وحدهما)، ولا
  // يتجاوز الإضافي سقفه في الإعدادات (المواصفات د25).
  const freeSlots = requireConfig(config.convoyConcurrentLimit, "convoyConcurrentLimit");
  const extraMax = requireConfig(config.convoyExtraSlotsMax, "convoyExtraSlotsMax");
  const extraSlots = Math.max(0, Math.min(extraMax, Number(userSnap.data()?.extraConvoySlots) || 0));
  const convoySlots = freeSlots + extraSlots;

  // خيار مدة الجمع (على غرار مسيرة الجمع في Whiteout Survival): كلما طالت
  // المدة كبرت الحمولة، بنسبة أقل لكل ساعة حتى يبقى للاعب النشط أفضلية معقولة.
  const options = requireConfig(config.convoyGatherOptions, "convoyGatherOptions");
  const option = Number.isInteger(optionIndex) ? options[optionIndex] : null;
  if (!option) {
    throw new functions.https.HttpsError("invalid-argument", "خيار مدة الجمع غير صالح");
  }
  const gatherHours = requireConfig(option.hours, `convoyGatherOptions.${optionIndex}.hours`);
  const loadMultiplier = requireConfig(option.multiplier, `convoyGatherOptions.${optionIndex}.multiplier`);

  // الحقول مولَّدة حتمياً من فهرس H3 (لا مستندات Firestore) — السيرفر يعيد
  // حساب نفس الدالة بالضبط، فلا يستطيع العميل ادعاء حقل غير موجود ولا
  // انتحال نوع مورد أثمن.
  const densityPercent = Math.max(0, Math.min(100, config.resourceDensityPercent ?? 100));
  if (!hasResourceField(fieldId, densityPercent)) {
    throw new functions.https.HttpsError("not-found", "الحقل غير موجود");
  }
  const resourceType = resourceTypeFor(fieldId, config.resourceSpawnRatio);

  // قيمة سالبة (أو غير موجودة) بـdailyCapConvoyPerResource = بلا سقف يومي
  // إطلاقاً — تبقى الآلية نفسها متاحة لإعادة تفعيلها لاحقاً برقم موجب من
  // أي لوحة تحكم بلا أي تعديل كود، بلا داعٍ لحذف هذا الفحص أو العدّاد.
  const dailyCap = config.dailyCapConvoyPerResource ?? -1;
  // الضيف: سقف إضافي على مجموع عربات اليوم لكل الموارد معاً.
  const guestCap = isGuest(context) ? guestLimit(config, "guestConvoyDailyCap") : null;
  const needsCounter = dailyCap >= 0 || guestCap !== null;
  const todayKey = getBaghdadDayKey();
  const counterRef = db.collection("users").doc(uid).collection("dailyCounters").doc(todayKey);

  // عدّاد اليوم (إن وُجد سقف) وعدد العربات النشطة قراءتان مستقلتان أخريان —
  // بالتوازي لنفس السبب أعلاه.
  const [counterSnap, activeConvoys] = await Promise.all([
    needsCounter ? counterRef.get() : Promise.resolve(null),
    db.collection("convoys")
      .where("ownerId", "==", uid)
      .where("status", "==", "enRoute")
      .limit(convoySlots + 1)
      .get(),
  ]);
  if (dailyCap >= 0) {
    const convoyCount = counterSnap.exists ? (counterSnap.data().convoy?.[resourceType] || 0) : 0;
    if (convoyCount >= dailyCap) {
      throw new functions.https.HttpsError("resource-exhausted", "بلغت السقف اليومي لعربات هذا المورد");
    }
  }
  if (guestCap !== null) {
    const convoysToday = counterSnap.exists
      ? Object.values(counterSnap.data().convoy || {}).reduce((sum, n) => sum + (n || 0), 0)
      : 0;
    if (convoysToday >= guestCap) {
      throw new functions.https.HttpsError(
        "resource-exhausted",
        `حساب الضيف يرسل ${guestCap} عربة باليوم فقط. ${REGISTER_HINT}`
      );
    }
  }
  if (activeConvoys.size >= convoySlots) {
    const locked = extraMax - extraSlots;
    throw new functions.https.HttpsError(
      "resource-exhausted",
      locked > 0
        ? `كل عرباتك بالطريق (${convoySlots}). يمكنك فتح ${extraSlotsLabel(locked)} من العرض الخاص`
        : `كل عرباتك بالطريق (${convoySlots}). انتظر عودة إحداها`
    );
  }

  const [fieldLat, fieldLng] = h3.cellToLatLng(fieldId);
  const distanceKm = haversineKm(base.lat, base.lng, fieldLat, fieldLng) * config.convoyCircuityFactor;
  const oneWayDurationMs = (distanceKm / config.convoySpeedKmh) * 3600 * 1000;
  // تبقى العربة عند الحقل مدة الخيار المختار ثم تعود بحمولتها.
  const gatherMs = gatherHours * 3600000;
  const now = Date.now();

  const convoyRef = db.collection("convoys").doc();

  // كتابتا وثيقة العربة وعدّاد اليوم مستقلتان (وثيقتان مختلفتان تماماً) —
  // بالتوازي أيضاً بدل التسلسل.
  await Promise.all([
    convoyRef.set({
      ownerId: uid,
      fieldId,
      resourceType,
      distanceKm,
      departAt: admin.firestore.Timestamp.fromMillis(now),
      oneWayDurationMs,
      arriveAtFieldAt: admin.firestore.Timestamp.fromMillis(now + oneWayDurationMs),
      gatherEndsAt: admin.firestore.Timestamp.fromMillis(now + oneWayDurationMs + gatherMs),
      returnAt: admin.firestore.Timestamp.fromMillis(now + 2 * oneWayDurationMs + gatherMs),
      status: "enRoute",
      gatherHours,
      loadMultiplier,
      quantity: null,
      critTier: null,
      ambushStatus: "none",
      collectedAt: null,
    }),
    counterRef.set({
      convoy: { [resourceType]: admin.firestore.FieldValue.increment(1) },
    }, { merge: true }),
  ]);

  return {
    convoyId: convoyRef.id,
    arriveAtFieldAt: now + oneWayDurationMs,
    gatherEndsAt: now + oneWayDurationMs + gatherMs,
    returnAt: now + 2 * oneWayDurationMs + gatherMs,
    distanceKm,
    gatherHours,
    loadMultiplier,
  };
});

// ── recallConvoy ──────────────────────────────────────────────────
// استرجاع العربة قبل انتهاء وقتها (على غرار استدعاء المسيرة في Whiteout Survival):
// - في طريق الذهاب: تعود من حيث وصلت، بالمدة التي قضتها في الطريق، وبلا حمولة.
// - أثناء الجمع: تعود فوراً بما جمعته حتى الآن (نسبة الوقت المنقضي من مدة الجمع)،
//   وتستغرق العودة زمن الطريق كاملاً.
// - في طريق العودة: لا شيء يُسترجع.
exports.recallConvoy = gameCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "يجب تسجيل الدخول");
  }
  const uid = context.auth.uid;
  const convoyId = data?.convoyId;
  if (typeof convoyId !== "string" || !convoyId) {
    throw new functions.https.HttpsError("invalid-argument", "معرّف عربة غير صالح");
  }
  const db = admin.firestore();
  const convoyRef = db.collection("convoys").doc(convoyId);
  const ts = (ms) => admin.firestore.Timestamp.fromMillis(ms);

  return db.runTransaction(async (tx) => {
    const snap = await tx.get(convoyRef);
    if (!snap.exists || snap.data().ownerId !== uid) {
      throw new functions.https.HttpsError("not-found", "العربة غير موجودة");
    }
    const convoy = snap.data();
    if (convoy.status !== "enRoute") {
      throw new functions.https.HttpsError("failed-precondition", "تم استلام هذه العربة مسبقاً");
    }
    const now = Date.now();
    const departAt = convoy.departAt.toMillis();
    const arriveAt = convoy.arriveAtFieldAt.toMillis();
    const gatherEndsAt = (convoy.gatherEndsAt || convoy.arriveAtFieldAt).toMillis();
    if (now >= gatherEndsAt) {
      throw new functions.https.HttpsError("failed-precondition", "العربة في طريق العودة بالفعل");
    }
    const loadMultiplier = requireConfig(convoy.loadMultiplier, "convoy.loadMultiplier");

    let patch;
    if (now < arriveAt) {
      const elapsed = now - departAt;
      patch = {
        arriveAtFieldAt: ts(now),
        gatherEndsAt: ts(now),
        returnAt: ts(now + elapsed),
        // نسبة ما قطعته من الطريق قبل أن تعود، ليرسم العميل العودة من موضعها.
        turnFraction: arriveAt > departAt ? elapsed / (arriveAt - departAt) : 0,
        loadMultiplier: 0,
      };
    } else {
      const gathered = gatherEndsAt > arriveAt ? (now - arriveAt) / (gatherEndsAt - arriveAt) : 1;
      const oneWay = convoy.oneWayDurationMs ?? (arriveAt - departAt);
      patch = {
        gatherEndsAt: ts(now),
        returnAt: ts(now + oneWay),
        loadMultiplier: loadMultiplier * gathered,
      };
    }
    patch.plannedLoadMultiplier = loadMultiplier;
    patch.recalledAt = ts(now);
    tx.update(convoyRef, patch);
    return {
      returnAt: patch.returnAt.toMillis(),
      loadMultiplier: patch.loadMultiplier,
    };
  });
});

// ── collectConvoy ─────────────────────────────────────────────────
exports.collectConvoy = gameCall(async (data, context) => {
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
  const userRef = db.collection("users").doc(uid);

  // ثلاث قراءات مستقلة تماماً — بالتوازي بدل التسلسل (نفس أسلوب sendConvoy)
  // لتقليل زمن الانتظار قبل تسليم المورد فور دخول العربة للقاعدة.
  const [convoySnap, config, baseSnap] = await Promise.all([
    convoyRef.get(),
    getGameCoreConfig(),
    db.collection("playerBases").doc(uid).get(),
  ]);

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

  const playerLevel = baseSnap.exists ? (baseSnap.data().hqLevel || 1) : 1;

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
  // الحمولة = قيمة الحصاد بالحضور × معامل خيار المدة المحفوظ بالعربة.
  const finalQuantity = Math.round(rawQuantity * requireConfig(convoy.loadMultiplier, "convoy.loadMultiplier"));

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

// ── harvestResource (الحضور الفعلي) ─────────────────────────────
exports.harvestResource = gameCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "يجب تسجيل الدخول");
  }
  const uid = context.auth.uid;
  const { fieldId, lat, lng } = data;

  if (typeof fieldId !== "string" || !fieldId ||
      !h3.isValidCell(fieldId) || h3.getResolution(fieldId) !== H3_RESOLUTION) {
    throw new functions.https.HttpsError("invalid-argument", "معرّف حقل غير صالح");
  }
  if (typeof lat !== "number" || typeof lng !== "number" ||
      !Number.isFinite(lat) || !Number.isFinite(lng) ||
      lat < -90 || lat > 90 || lng < -180 || lng > 180) {
    throw new functions.https.HttpsError("invalid-argument", "إحداثيات غير صالحة");
  }

  // الوقوف داخل الحقل = تساوي فهرس خلية موقع اللاعب مع فهرس خلية الحقل نفسه —
  // كافٍ تماماً بما أن خلايا H3 تقسّم الأرض بلا تداخل، فلا حاجة لفحص "نقطة
  // داخل مضلع" منفصل.
  if (h3.latLngToCell(lat, lng, H3_RESOLUTION) !== fieldId) {
    throw new functions.https.HttpsError("failed-precondition", "يجب الوقوف داخل حدود الحقل");
  }

  const db = admin.firestore();
  const userRef = db.collection("users").doc(uid);
  const todayKey = getBaghdadDayKey();
  const counterRef = userRef.collection("dailyCounters").doc(todayKey);
  const harvestStateRef = userRef.collection("private").doc("harvestState");

  const [config, baseSnap, counterSnap, harvestStateSnap] = await Promise.all([
    getGameCoreConfig(),
    db.collection("playerBases").doc(uid).get(),
    counterRef.get(),
    harvestStateRef.get(),
  ]);

  const densityPercent = Math.max(0, Math.min(100, config.resourceDensityPercent ?? 100));
  if (!hasResourceField(fieldId, densityPercent)) {
    throw new functions.https.HttpsError("not-found", "الحقل غير موجود");
  }
  const resourceType = resourceTypeFor(fieldId, config.resourceSpawnRatio);

  const harvestedFieldIds = counterSnap.exists ? (counterSnap.data().harvestedFieldIds || {}) : {};
  if (harvestedFieldIds[fieldId]) {
    throw new functions.https.HttpsError("resource-exhausted", "تم حصاد هذا الحقل مسبقاً اليوم");
  }
  const dailyCap = config.dailyCapPresencePerResource ?? 3;
  const harvestedCountForType = Object.keys(harvestedFieldIds)
    .filter((id) => resourceTypeFor(id, config.resourceSpawnRatio) === resourceType)
    .length;
  if (harvestedCountForType >= dailyCap) {
    throw new functions.https.HttpsError("resource-exhausted", "بلغت السقف اليومي لحصاد هذا المورد حضورياً");
  }

  // فحص واقعية سرعة التنقل — لا موقع سابق موثَّق = أول حصاد للاعب، يُتخطّى الفحص.
  const lastKnownLocation = harvestStateSnap.exists ? harvestStateSnap.data().lastKnownLocation : null;
  const now = Date.now();
  if (lastKnownLocation) {
    const elapsedHours = (now - lastKnownLocation.at) / 3600000;
    if (elapsedHours > 0) {
      const distKm = haversineKm(lastKnownLocation.lat, lastKnownLocation.lng, lat, lng);
      const impliedSpeedKmh = distKm / elapsedHours;
      const maxSpeed = config.maxRealisticTravelSpeedKmh ?? 130;
      if (impliedSpeedKmh > maxSpeed) {
        throw new functions.https.HttpsError("failed-precondition", "تنقل غير واقعي، حاول لاحقاً");
      }
    }
  }

  const playerLevel = baseSnap.exists ? (baseSnap.data().hqLevel || 1) : 1;
  let isWithinHomeland = false;
  if (baseSnap.exists) {
    const base = baseSnap.data();
    const [fieldLat, fieldLng] = h3.cellToLatLng(fieldId);
    const distMeters = haversineKm(base.lat, base.lng, fieldLat, fieldLng) * 1000;
    isWithinHomeland = distMeters <= config.homelandBonusRadiusMeters;
  }

  // القيمة الكاملة لحصاد واحد (بلا معامل حمولة العربة).
  const { quantity: rawQuantity, critTier } = computeHarvestQuantity(
    config, resourceType, playerLevel, isWithinHomeland
  );
  const finalQuantity = Math.round(rawQuantity);

  const batch = db.batch();
  if (resourceType === "gold") {
    batch.set(userRef, { gold: admin.firestore.FieldValue.increment(finalQuantity) }, { merge: true });
  } else {
    batch.set(userRef, {
      resources: { [resourceType]: admin.firestore.FieldValue.increment(finalQuantity) },
    }, { merge: true });
  }
  batch.set(counterRef, {
    harvest: { [resourceType]: admin.firestore.FieldValue.increment(1) },
    harvestedFieldIds: { [fieldId]: true },
  }, { merge: true });
  batch.set(harvestStateRef, { lastKnownLocation: { lat, lng, at: now } }, { merge: true });
  await batch.commit();

  return { quantity: finalQuantity, critTier, resourceType };
});
