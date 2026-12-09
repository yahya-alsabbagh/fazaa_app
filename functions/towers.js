// الأبراج الدفاعية (المواصفات 5، 6.2). كل نوع برج مُعرَّف تحت `towers` في
// game_core_config، ومواقع الأبراج على سور القاعدة تُفتح بمستوى مسبك الدفاعات
// (`buildings.defenseFoundry.towerSlotsTable`). البرج يُبنى مرة واحدة في
// موقعه، وقوته تأتي من مستوى تقنية نوعه (1-10)، وهي تشمل كل الأبراج من
// النوع نفسه. راجع docs/towers.md.

const functions = require("firebase-functions");
const { gameCall } = require("./region");
const admin = require("firebase-admin");
const {
  getGameCoreConfig,
  requireConfig,
  settleBase,
  reserveBuilder,
  assertAffordable,
  deductionPatch,
} = require("./game_rules");

const FOUNDRY = "defenseFoundry";

function towerDef(config, towerId) {
  const def = config.towers?.[towerId];
  if (!def) throw new functions.https.HttpsError("not-found", "هذا البرج غير موجود");
  const name = def.displayName || towerId;
  if (def.enabled === false) {
    throw new functions.https.HttpsError("failed-precondition", def.lockedReason || `${name} غير متاح حالياً`);
  }
  return { def, name };
}

function foundryState(config, state) {
  const foundry = requireConfig(config.buildings?.[FOUNDRY], `buildings.${FOUNDRY}`);
  const level = state.buildings[FOUNDRY]?.level || 0;
  const name = foundry.displayName || FOUNDRY;
  if (level < 1) {
    throw new functions.https.HttpsError("failed-precondition", `ابنِ ${name} أولاً`);
  }
  const slots = requireConfig(foundry.towerSlotsTable, `buildings.${FOUNDRY}.towerSlotsTable`)[`level${level}`];
  return { level, name, slots: requireConfig(slots, `towerSlotsTable.level${level}`) };
}

async function withBase(uid, fn) {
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
    const userData = userSnap.exists ? userSnap.data() : {};
    return fn({ tx, baseRef, userRef, state, userData, now });
  });
}

// ── buildTower ───────────────────────────────────────────────────
// يبني برجاً من نوع `towerId` في موقع فارغ `slot` على السور.
exports.buildTower = gameCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "يجب تسجيل الدخول");
  }
  const slot = data?.slot;
  const towerId = data?.towerId;
  if (!Number.isInteger(slot) || slot < 0 || typeof towerId !== "string") {
    throw new functions.https.HttpsError("invalid-argument", "slot وtowerId مطلوبان");
  }
  const config = await getGameCoreConfig();
  const { def, name } = towerDef(config, towerId);

  return withBase(context.auth.uid, ({ tx, baseRef, userRef, state, userData, now }) => {
    const foundry = foundryState(config, state);
    if (slot >= foundry.slots) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        `هذا الموقع مقفل. طوّر ${foundry.name} لتفتح مواقع أكثر`
      );
    }
    if (state.towers[String(slot)]) {
      throw new functions.https.HttpsError("failed-precondition", "في هذا الموقع برج بالفعل");
    }
    const cost = requireConfig(def.buildCost, `towers.${towerId}.buildCost`);
    const minutes = requireConfig(def.buildMinutes, `towers.${towerId}.buildMinutes`);
    assertAffordable(config, userData, cost);
    const builder = reserveBuilder(config, userData, state.activeConstructions, now);

    const completeAt = Math.round(now + minutes * 60000);
    tx.update(userRef, { ...deductionPatch(cost), ...builder.userPatch });
    tx.update(baseRef, {
      ...state.patch,
      [`towers.${slot}`]: { type: towerId, startedAt: now, completeAt },
    });
    return { slot, towerId, completeAt, name, trialActivated: builder.trialActivated };
  });
});

// ── startTowerTech ───────────────────────────────────────────────
// يطوّر مستوى تقنية نوع برج (المواصفات 6.2) في مسبك الدفاعات. تطوير واحد في
// الوقت نفسه، ولا يشغل عامل بناء. كل مستوى يحتاج المسبك بمستوى معيّن.
exports.startTowerTech = gameCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "يجب تسجيل الدخول");
  }
  const towerId = data?.towerId;
  if (typeof towerId !== "string") {
    throw new functions.https.HttpsError("invalid-argument", "towerId مطلوب");
  }
  const config = await getGameCoreConfig();
  const { def, name } = towerDef(config, towerId);
  const tech = requireConfig(config.towerTech, "towerTech");

  return withBase(context.auth.uid, ({ tx, baseRef, userRef, state, userData, now }) => {
    const foundry = foundryState(config, state);
    if (state.towerTechUpgrade) {
      throw new functions.https.HttpsError("failed-precondition", `يجري تطوير في ${foundry.name} الآن. انتظر حتى يكتمل`);
    }
    const current = state.towerTech[towerId] || 1;
    const targetLevel = current + 1;
    if (targetLevel > requireConfig(tech.maxLevel, "towerTech.maxLevel")) {
      throw new functions.https.HttpsError("failed-precondition", `${name} بأقصى مستوى تقنية`);
    }
    const key = `level${targetLevel}`;
    const needFoundry = requireConfig(tech.requiresFoundryLevel?.[key], `towerTech.requiresFoundryLevel.${key}`);
    if (foundry.level < needFoundry) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        `المستوى ${targetLevel} يحتاج ${foundry.name} مستوى ${needFoundry}`
      );
    }
    const multiplier = requireConfig(tech.costMultiplierTable?.[key], `towerTech.costMultiplierTable.${key}`);
    const cost = {};
    for (const [resource, amount] of Object.entries(requireConfig(def.buildCost, `towers.${towerId}.buildCost`))) {
      cost[resource] = Math.round(amount * multiplier);
    }
    for (const [resource, amount] of Object.entries(def.techExtraCost?.[key] || {})) {
      cost[resource] = (cost[resource] || 0) + amount;
    }
    const minutes = requireConfig(tech.timeTableMinutes?.[key], `towerTech.timeTableMinutes.${key}`);
    assertAffordable(config, userData, cost);

    const completeAt = Math.round(now + minutes * 60000);
    tx.update(userRef, deductionPatch(cost));
    tx.update(baseRef, {
      ...state.patch,
      towerTechUpgrade: { towerId, targetLevel, startedAt: now, completeAt },
    });
    return { towerId, targetLevel, completeAt };
  });
});
