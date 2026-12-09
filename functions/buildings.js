// المباني العامة (المواصفات 4.1، 4.2). كل مبنى مُعرَّف بسطر واحد تحت
// `buildings` بـgame_core_config — إضافة مبنى جديد = إضافة سطر، بلا كود.
// مركز القيادة له مساره الخاص بـbase.js. راجع docs/buildings_army.md.

const functions = require("firebase-functions");
const { gameCall } = require("./region");
const admin = require("firebase-admin");
const {
  getGameCoreConfig,
  requireConfig,
  buildingUpgradeSpec,
  settleBase,
  reserveBuilder,
  secondBuilderActive,
  assertAffordable,
  deductionPatch,
} = require("./game_rules");

// ── startBuildingUpgrade ─────────────────────────────────────────
// يبني المبنى (المستوى 1) أو يرقّيه للمستوى التالي.
exports.startBuildingUpgrade = gameCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "يجب تسجيل الدخول");
  }
  const buildingId = data?.buildingId;
  if (typeof buildingId !== "string" || !buildingId) {
    throw new functions.https.HttpsError("invalid-argument", "buildingId مطلوب");
  }
  const config = await getGameCoreConfig();
  const def = config.buildings?.[buildingId];
  if (!def || def.enabled === false) {
    throw new functions.https.HttpsError("not-found", "هذا المبنى غير متاح");
  }

  const uid = context.auth.uid;
  const db = admin.firestore();
  const baseRef = db.collection("playerBases").doc(uid);
  const userRef = db.collection("users").doc(uid);

  return db.runTransaction(async (tx) => {
    const [baseSnap, userSnap] = await Promise.all([tx.get(baseRef), tx.get(userRef)]);
    if (!baseSnap.exists) {
      throw new functions.https.HttpsError("failed-precondition", "يجب بناء قاعدة أولاً");
    }
    const now = Date.now();
    const state = settleBase(baseSnap.data(), now);
    const name = def.displayName || buildingId;

    if (state.upgrades[buildingId]) {
      throw new functions.https.HttpsError("failed-precondition", `${name} قيد البناء بالفعل`);
    }
    const unlockLevel = requireConfig(def.unlockHqLevel, `buildings.${buildingId}.unlockHqLevel`);
    if (state.hqLevel < unlockLevel) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        `${name} يفتح بمستوى ${unlockLevel} لمركز القيادة`
      );
    }

    const targetLevel = (state.buildings[buildingId]?.level || 0) + 1;
    const spec = buildingUpgradeSpec(config, def, targetLevel);
    if (targetLevel > spec.maxLevel) {
      throw new functions.https.HttpsError("failed-precondition", `${name} بأقصى مستوى متاح حالياً`);
    }
    // المواصفات 4.2: لا يتجاوز أي مبنى مستوى مركز القيادة.
    if (targetLevel > state.hqLevel) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        `طوّر مركز القيادة لمستوى ${targetLevel} أولاً`
      );
    }
    const userData = userSnap.exists ? userSnap.data() : {};
    assertAffordable(config, userData, spec.cost);
    const builder = reserveBuilder(config, userData, state.activeConstructions, now);

    const completeAt = Math.round(now + spec.minutes * 60000);
    tx.update(userRef, { ...deductionPatch(spec.cost), ...builder.userPatch });
    tx.update(baseRef, {
      ...state.patch,
      [`buildingUpgrades.${buildingId}`]: { targetLevel, startedAt: now, completeAt },
      // مبنى الإنتاج يبدي ينتج أول ما يخلص بناؤه.
      ...(targetLevel === 1 && def.production ? { [`productionAt.${buildingId}`]: completeAt } : {}),
    });

    return { buildingId, targetLevel, completeAt, trialActivated: builder.trialActivated };
  });
});

// ── rentSecondBuilder ────────────────────────────────────────────
// إيجار العامل الثاني بالجواهر (المواصفات 17.1). لو العامل فعّال، المدة
// تنضاف على نهايته الحالية. الشراء الدائم يجي من عرض بفلوس حقيقية، وتمنحه
// الإدارة (`builders.secondPermanent`).
exports.rentSecondBuilder = gameCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "يجب تسجيل الدخول");
  }
  const config = await getGameCoreConfig();
  const second = requireConfig(config.secondBuilder, "secondBuilder");
  const userRef = admin.firestore().collection("users").doc(context.auth.uid);

  return admin.firestore().runTransaction(async (tx) => {
    const userSnap = await tx.get(userRef);
    const userData = userSnap.exists ? userSnap.data() : {};
    if (userData.builders?.secondPermanent === true) {
      throw new functions.https.HttpsError("failed-precondition", "العامل الثاني عندك دائم");
    }
    const gems = userData.gems || 0;
    if (gems < second.rentGemPrice) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        `الجواهر ما تكفي. تحتاج ${second.rentGemPrice} وعندك ${gems}`
      );
    }
    const now = Date.now();
    const from = secondBuilderActive(userData, now) ? Math.max(now, userData.builders?.secondUntil || 0) : now;
    const secondUntil = from + second.rentHours * 3600000;
    tx.set(userRef, {
      gems: admin.firestore.FieldValue.increment(-second.rentGemPrice),
      builders: { secondUntil },
    }, { merge: true });
    return { secondUntil };
  });
});
