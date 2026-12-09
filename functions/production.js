// مباني الإنتاج (المواصفات 3.3، 4.3): محطة الطاقة (نفط ← طاقة) والمصهر
// (حديد + طاقة ← فولاذ)، وأي مبنى بيه `production` بالإعدادات. الإنتاج كسول
// (بلا cron): يتجمع من `productionAt.<id>` لحد `capacityHours`، واللاعب يجمعه
// بضغطة. راجع docs/buildings_army.md.

const functions = require("firebase-functions");
const { gameCall } = require("./region");
const admin = require("firebase-admin");
const {
  getGameCoreConfig,
  settleBase,
  productionSpec,
  accruedProduction,
  balanceOf,
  resourceName,
} = require("./game_rules");

const fieldOf = (resource) => (resource === "gold" ? "gold" : `resources.${resource}`);

// ── collectProduction ────────────────────────────────────────────
// يحوّل المتجمّع لمورد. لو المدخلات ما تكفي كلشي، يجمع اللي يكفي، والباقي
// يبقى متجمّع بالمبنى (ما يضيع).
exports.collectProduction = gameCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "يجب تسجيل الدخول");
  }
  const buildingId = data?.buildingId;
  if (typeof buildingId !== "string" || !buildingId) {
    throw new functions.https.HttpsError("invalid-argument", "buildingId مطلوب");
  }
  const config = await getGameCoreConfig();
  const def = config.buildings?.[buildingId];
  if (!def || def.enabled === false || !def.production) {
    throw new functions.https.HttpsError("not-found", "هذا المبنى ما ينتج");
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
    const base = baseSnap.data();
    const state = settleBase(base, now);
    const level = state.buildings[buildingId]?.level || 0;
    const spec = productionSpec(def, level);
    const name = def.displayName || buildingId;
    if (!spec) {
      throw new functions.https.HttpsError("failed-precondition", `ابنِ ${name} أولاً`);
    }
    const productionAt = base.productionAt?.[buildingId];
    const { amount: accrued, from } = accruedProduction(spec, productionAt, now);
    if (accrued < 1) {
      throw new functions.https.HttpsError("failed-precondition", "بعد ما تجمّع شي");
    }

    const userData = userSnap.exists ? userSnap.data() : {};
    let amount = accrued;
    for (const [resource, perUnit] of Object.entries(spec.inputs)) {
      if (perUnit > 0) amount = Math.min(amount, Math.floor(balanceOf(userData, resource) / perUnit));
    }
    if (amount < 1) {
      const needed = Object.entries(spec.inputs)
        .filter(([resource, perUnit]) => balanceOf(userData, resource) < perUnit)
        .map(([resource]) => resourceName(config, resource));
      throw new functions.https.HttpsError("failed-precondition", `ينقصك ${needed.join(" و")} حتى تجمع إنتاج ${name}`);
    }

    const userPatch = { [fieldOf(spec.output)]: admin.firestore.FieldValue.increment(amount) };
    for (const [resource, perUnit] of Object.entries(spec.inputs)) {
      const used = Math.ceil(amount * perUnit);
      if (used > 0) userPatch[fieldOf(resource)] = admin.firestore.FieldValue.increment(-used);
    }
    // جمع كلشي: الفترة تبدي من هسه. جمع جزئي: الباقي يبقى متجمّع.
    const nextAt = amount >= accrued ? now : Math.round(from + (amount / spec.ratePerHour) * 3600000);

    tx.update(userRef, userPatch);
    tx.update(baseRef, { ...state.patch, [`productionAt.${buildingId}`]: nextAt });
    return { output: spec.output, amount, remaining: accrued - amount };
  });
});
