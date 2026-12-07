// Layer A — ترقية مركز القيادة (القاعدة) بالموارد.
// الكلفة والوقت من معادلة `hqUpgrade` بـgame_core_config (المواصفات 4.2/4.5)،
// مع أي قيمة صريحة لمستوى معيّن بـ`hqUpgradeCost`/`hqUpgradeTimeMinutes`.
// راجع docs/buildings_army.md.

const functions = require("firebase-functions");
const admin = require("firebase-admin");
const { isGuest, guestLimit, REGISTER_HINT } = require("./guest");
const {
  getGameCoreConfig,
  requireConfig,
  hqUpgradeSpec,
  settleBase,
  assertAffordable,
  deductionPatch,
} = require("./game_rules");

// ── startHqUpgrade ───────────────────────────────────────────────
exports.startHqUpgrade = functions.https.onCall(async (data, context) => {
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
    const slots = requireConfig(config.buildQueueSlots, "buildQueueSlots");
    if (state.activeConstructions >= slots) {
      throw new functions.https.HttpsError("failed-precondition", "عمّال البناء مشغولين. انتظر لما يخلص البناء الحالي");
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

    const completeAt = Math.round(now + spec.minutes * 60000);
    tx.update(userRef, deductionPatch(spec.cost));
    tx.update(baseRef, {
      ...state.patch,
      hqUpgrade: { targetLevel, startedAt: now, completeAt },
    });

    return { targetLevel, completeAt };
  });
});

// ── completeHqUpgrade ────────────────────────────────────────────
// تقييم كسول — بلا أي cron، نفس فكرة collectConvoy: الجاهزية تُحسب عند
// الاستدعاء (`now >= completeAt`)، لا تُخزَّن كحالة منفصلة. أي عملية بناء
// لاحقة تثبّت الترقية المنتهية أيضاً (settleBase)، فهذا الاستدعاء للعرض الفوري.
exports.completeHqUpgrade = functions.https.onCall(async (data, context) => {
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
