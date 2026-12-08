// تدريب القوات (المواصفات 6.1، 8.3). كل وحدة مُعرَّفة تحت `units`
// بـgame_core_config، ومعها المبنى اللي يدرّبها (`trainedIn`).
//
// الجيش بوثيقة `armies/{uid}` يقرأها صاحبها فقط (firestore.rules)، حتى ما
// يقدر أحد يشوف قوات غيره. التدريب كسول: الوحدات الجاهزة تُحسب من الوقت،
// وتُثبَّت عند أي عملية لاحقة على الجيش. راجع docs/buildings_army.md.

const functions = require("firebase-functions");
const { gameCall } = require("./region");
const admin = require("firebase-admin");
const {
  getGameCoreConfig,
  requireConfig,
  settleBase,
  armyCapacity,
  settleArmy,
  queueEndsAt,
  armyUsedStorage,
  assertAffordable,
  deductionPatch,
} = require("./game_rules");

// ── trainUnits ───────────────────────────────────────────────────
exports.trainUnits = gameCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "يجب تسجيل الدخول");
  }
  const unitId = data?.unitId;
  const count = data?.count;
  if (typeof unitId !== "string" || !Number.isInteger(count) || count < 1) {
    throw new functions.https.HttpsError("invalid-argument", "unitId وعدد صحيح موجب مطلوبين");
  }
  const config = await getGameCoreConfig();
  const def = config.units?.[unitId];
  if (!def) {
    throw new functions.https.HttpsError("not-found", "هذه الوحدة غير موجودة");
  }
  const unitName = def.displayName || unitId;
  if (def.enabled === false) {
    throw new functions.https.HttpsError(
      "failed-precondition",
      def.lockedReason || `${unitName} غير متاح حالياً`
    );
  }
  const trainedIn = requireConfig(def.trainedIn, `units.${unitId}.trainedIn`);
  const baseSecondsPerUnit = requireConfig(def.trainSeconds, `units.${unitId}.trainSeconds`);
  const storage = requireConfig(def.storage, `units.${unitId}.storage`);
  const maxBatches = requireConfig(config.trainingQueueMaxBatches, "trainingQueueMaxBatches");

  const uid = context.auth.uid;
  const db = admin.firestore();
  const baseRef = db.collection("playerBases").doc(uid);
  const userRef = db.collection("users").doc(uid);
  const armyRef = db.collection("armies").doc(uid);

  return db.runTransaction(async (tx) => {
    const [baseSnap, userSnap, armySnap] = await Promise.all([
      tx.get(baseRef), tx.get(userRef), tx.get(armyRef),
    ]);
    if (!baseSnap.exists) {
      throw new functions.https.HttpsError("failed-precondition", "يجب بناء قاعدة أولاً");
    }
    const now = Date.now();
    const base = settleBase(baseSnap.data(), now);

    const buildingDef = config.buildings?.[trainedIn] || {};
    const buildingName = buildingDef.displayName || trainedIn;
    const buildingLevel = base.buildings[trainedIn]?.level || 0;
    const requiredLevel = def.requiresBuildingLevel ?? 1;
    if (buildingLevel < requiredLevel) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        requiredLevel > 1
          ? `${unitName} يحتاج ${buildingName} مستوى ${requiredLevel}`
          : `ابنِ ${buildingName} أولاً حتى تدرّب ${unitName}`
      );
    }

    const army = settleArmy(armySnap.exists ? armySnap.data() : {}, now);
    const queue = army.queues[trainedIn] || [];
    if (queue.length >= maxBatches) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        `طابور ${buildingName} ممتلئ (${maxBatches} دفعات). انتظر لما تخلص دفعة`
      );
    }

    const capacity = armyCapacity(config, base.hqLevel);
    const used = armyUsedStorage(config, army);
    if (used + count * storage > capacity) {
      const fits = Math.max(0, Math.floor((capacity - used) / storage));
      throw new functions.https.HttpsError(
        "failed-precondition",
        `سعة الجيش ما تكفي (${used}/${capacity}). تكدر تدرّب ${fits} بس. طوّر مركز القيادة حتى تكبر السعة`
      );
    }

    const cost = {};
    for (const [resource, amount] of Object.entries(requireConfig(def.cost, `units.${unitId}.cost`))) {
      cost[resource] = amount * count;
    }
    const userData = userSnap.exists ? userSnap.data() : {};
    assertAffordable(config, userData, cost);

    // كل مستوى للمبنى بعد الأول يزيد سرعة التدريب (`trainingSpeedBonusPerLevel`).
    const speed = 1 + (buildingDef.trainingSpeedBonusPerLevel || 0) * (buildingLevel - 1);
    const secondsPerUnit = Math.round((baseSecondsPerUnit / speed) * 10) / 10;
    const startAt = Math.max(now, queueEndsAt(queue));
    const batch = { unitId, count, startAt, secondsPerUnit };
    army.queues[trainedIn] = [...queue, batch];

    tx.update(userRef, deductionPatch(cost));
    if (Object.keys(base.patch).length) tx.update(baseRef, base.patch);
    tx.set(armyRef, { units: army.units, queues: army.queues, updatedAt: now });

    return { unitId, count, completeAt: startAt + count * secondsPerUnit * 1000 };
  });
});
