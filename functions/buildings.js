// المباني العامة (المواصفات 4.1، 4.2). كل مبنى مُعرَّف بسطر واحد تحت
// `buildings` بـgame_core_config — إضافة مبنى جديد = إضافة سطر، بلا كود.
// مركز القيادة له مساره الخاص بـbase.js. راجع docs/buildings_army.md.

const functions = require("firebase-functions");
const admin = require("firebase-admin");
const {
  getGameCoreConfig,
  requireConfig,
  buildingUpgradeSpec,
  settleBase,
  assertAffordable,
  deductionPatch,
} = require("./game_rules");

// ── startBuildingUpgrade ─────────────────────────────────────────
// يبني المبنى (المستوى 1) أو يرقّيه للمستوى التالي.
exports.startBuildingUpgrade = functions.https.onCall(async (data, context) => {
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
    const slots = requireConfig(config.buildQueueSlots, "buildQueueSlots");
    if (state.activeConstructions >= slots) {
      throw new functions.https.HttpsError("failed-precondition", "عمّال البناء مشغولين. انتظر لما يخلص البناء الحالي");
    }

    const userData = userSnap.exists ? userSnap.data() : {};
    assertAffordable(config, userData, spec.cost);

    const completeAt = Math.round(now + spec.minutes * 60000);
    tx.update(userRef, deductionPatch(spec.cost));
    tx.update(baseRef, {
      ...state.patch,
      [`buildingUpgrades.${buildingId}`]: { targetLevel, startedAt: now, completeAt },
    });

    return { buildingId, targetLevel, completeAt };
  });
});
