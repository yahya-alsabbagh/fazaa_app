// Layer A — ترقية مركز القيادة (القاعدة) بالموارد.
// الكلفة والوقت من معادلة `hqUpgrade` بـgame_core_config (المواصفات 4.2/4.5)،
// مع أي قيمة صريحة لمستوى معيّن بـ`hqUpgradeCost`/`hqUpgradeTimeMinutes`.
// راجع docs/buildings_army.md.

const functions = require("firebase-functions");
const { gameCall } = require("./region");
const admin = require("firebase-admin");
const { isGuest, guestLimit, REGISTER_HINT } = require("./guest");
const {
  getGameCoreConfig,
  hqUpgradeSpec,
  settleBase,
  reserveBuilder,
  assertAffordable,
  deductionPatch,
  requireConfig,
} = require("./game_rules");
const { encodeGeohash, geohashNeighborhood, distanceMeters } = require("./geo");

// ── placeBase ────────────────────────────────────────────────────
// تثبيت القاعدة لأول مرة (المواصفات 9.2). السيرفر يكتبها حتى يضمن:
// قاعدة وحدة لكل لاعب، والحد الأدنى بين القواعد (`baseMinDistanceMeters`)،
// وحقل `gh5` الصحيح اللي تنقرا بيه القواعد القريبة على الخريطة.
exports.placeBase = gameCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "يجب تسجيل الدخول");
  }
  const uid = context.auth.uid;
  const lat = Number(data?.lat);
  const lng = Number(data?.lng);
  if (!Number.isFinite(lat) || !Number.isFinite(lng) || Math.abs(lat) > 90 || Math.abs(lng) > 180) {
    throw new functions.https.HttpsError("invalid-argument", "موقع غير صالح");
  }
  const playerName = String(data?.playerName || "").trim().slice(0, 30) || "لاعب";
  const db = admin.firestore();
  const config = await getGameCoreConfig();
  const minDistance = requireConfig(config.baseMinDistanceMeters, "baseMinDistanceMeters");
  const baseRef = db.collection("playerBases").doc(uid);

  const nearby = await db.collection("playerBases")
    .where("gh5", "in", geohashNeighborhood(lat, lng))
    .get();
  for (const doc of nearby.docs) {
    if (doc.id === uid) continue;
    const other = doc.data();
    const d = distanceMeters(lat, lng, other.lat, other.lng);
    if (d < minDistance) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        `قريب جداً من قاعدة لاعب آخر (${Math.round(d)}م). الحد الأدنى ${minDistance}م.`
      );
    }
  }

  // موارد البداية (`starterResources`) تُمنح مع تثبيت القاعدة في الدفعة نفسها،
  // فلا تُمنح إلا مرة واحدة: إنشاء القاعدة يفشل إن كانت موجودة.
  const starter = requireConfig(config.starterResources, "starterResources");
  const starterPatch = {};
  for (const [resource, amount] of Object.entries(starter)) {
    if (!(amount > 0)) continue;
    if (resource === "gold") starterPatch.gold = admin.firestore.FieldValue.increment(amount);
    else (starterPatch.resources ||= {})[resource] = admin.firestore.FieldValue.increment(amount);
  }
  try {
    const batch = db.batch();
    batch.create(baseRef, {
      ownerId: uid,
      lat,
      lng,
      gh5: encodeGeohash(lat, lng),
      playerName,
      hqLevel: 1,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    if (Object.keys(starterPatch).length) {
      batch.set(db.collection("users").doc(uid), starterPatch, { merge: true });
    }
    await batch.commit();
  } catch (e) {
    if (e.code === 6) {
      throw new functions.https.HttpsError("already-exists", "لديك قاعدة بالفعل.");
    }
    throw e;
  }
  return { ok: true };
});

// ── startHqUpgrade ───────────────────────────────────────────────
exports.startHqUpgrade = gameCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "يجب تسجيل الدخول");
  }
  const uid = context.auth.uid;
  const db = admin.firestore();
  const baseRef = db.collection("playerBases").doc(uid);
  const userRef = db.collection("users").doc(uid);
  const config = await getGameCoreConfig();

  // معاملة واحدة (قراءة + تحقق + خصم + تعيين الترقية الجارية) لمنع خصم
  // مضاعف لو ضغط اللاعب "طوّر" مرتين متتاليتين بسرعة.
  return db.runTransaction(async (tx) => {
    const [baseSnap, userSnap] = await Promise.all([tx.get(baseRef), tx.get(userRef)]);
    if (!baseSnap.exists) {
      throw new functions.https.HttpsError("failed-precondition", "يجب بناء قاعدة أولاً");
    }
    const now = Date.now();
    const state = settleBase(baseSnap.data(), now);
    if (state.hqUpgrade) {
      throw new functions.https.HttpsError("failed-precondition", "توجد ترقية جارية بالفعل");
    }
    const targetLevel = state.hqLevel + 1;
    const spec = hqUpgradeSpec(config, targetLevel);
    if (!spec) {
      throw new functions.https.HttpsError("failed-precondition", "أقصى مستوى متاح حالياً");
    }
    if (isGuest(context)) {
      const maxLevel = guestLimit(config, "guestMaxHqLevel");
      if (targetLevel > maxLevel) {
        throw new functions.https.HttpsError(
          "permission-denied",
          `حساب الضيف يصل حتى المستوى ${maxLevel} فقط. ${REGISTER_HINT}`
        );
      }
    }

    const userData = userSnap.exists ? userSnap.data() : {};
    assertAffordable(config, userData, spec.cost);
    const builder = reserveBuilder(config, userData, state.activeConstructions, now);

    const completeAt = Math.round(now + spec.minutes * 60000);
    tx.update(userRef, { ...deductionPatch(spec.cost), ...builder.userPatch });
    tx.update(baseRef, {
      ...state.patch,
      hqUpgrade: { targetLevel, startedAt: now, completeAt },
    });

    return { targetLevel, completeAt, trialActivated: builder.trialActivated };
  });
});

// ── completeHqUpgrade ────────────────────────────────────────────
// تقييم كسول — بلا أي cron، نفس فكرة collectConvoy: الجاهزية تُحسب عند
// الاستدعاء (`now >= completeAt`)، لا تُخزَّن كحالة منفصلة. أي عملية بناء
// لاحقة تثبّت الترقية المنتهية أيضاً (settleBase)، فهذا الاستدعاء للعرض الفوري.
exports.completeHqUpgrade = gameCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "يجب تسجيل الدخول");
  }
  const uid = context.auth.uid;
  const baseRef = admin.firestore().collection("playerBases").doc(uid);

  return admin.firestore().runTransaction(async (tx) => {
    const baseSnap = await tx.get(baseRef);
    if (!baseSnap.exists) {
      throw new functions.https.HttpsError("failed-precondition", "لا توجد قاعدة");
    }
    const upgrade = baseSnap.data().hqUpgrade;
    if (!upgrade) {
      throw new functions.https.HttpsError("failed-precondition", "لا توجد ترقية جارية");
    }
    if (Date.now() < upgrade.completeAt) {
      throw new functions.https.HttpsError("failed-precondition", "الترقية لم تكتمل بعد");
    }

    tx.update(baseRef, {
      hqLevel: upgrade.targetLevel,
      hqUpgrade: admin.firestore.FieldValue.delete(),
    });
    return { hqLevel: upgrade.targetLevel };
  });
});
