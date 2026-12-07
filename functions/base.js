// Layer A — ترقية مركز القيادة (القاعدة) بالموارد فقط بهذه المرحلة.
// راجع docs/prompt_resources_final.md §8 للتكلفة/الوقت — كلها تُقرأ من
// config/game_core_config، لا رقم واحد مكتوب هنا مباشرة.

const functions = require("firebase-functions");
const admin = require("firebase-admin");
const { isGuest, guestLimit, REGISTER_HINT } = require("./guest");

// نسخة محلية صغيرة عمداً (لا استيراد من resources.js): أي رمز يُضاف لصادرات
// ذلك الملف يُدمَج تلقائياً بصادرات functions/index.js عبر
// `Object.assign(exports, require("./resources"))`، فقد يُفسَّر خطأً كدالة
// قابلة للنشر.
async function getGameCoreConfig() {
  const snap = await admin.firestore().collection("config").doc("game_core_config").get();
  if (!snap.exists) {
    throw new functions.https.HttpsError("failed-precondition", "game_core_config غير موجود");
  }
  return snap.data();
}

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
    const base = baseSnap.data();
    if (base.hqUpgrade) {
      throw new functions.https.HttpsError("failed-precondition", "توجد ترقية جارية بالفعل");
    }

    const currentLevel = base.hqLevel || 1;
    const targetLevel = currentLevel + 1;
    const cost = config.hqUpgradeCost?.[`level${targetLevel}`];
    if (!cost) {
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
    const iron = userData.resources?.iron || 0;
    const gold = userData.gold || 0;
    if (iron < cost.iron || gold < cost.gold) {
      throw new functions.https.HttpsError("failed-precondition", "الموارد غير كافية للترقية");
    }

    const minutes = config.hqUpgradeTimeMinutes?.[`level${targetLevel}`] ?? 20;
    const now = Date.now();
    const completeAt = now + minutes * 60000;

    tx.update(userRef, {
      "resources.iron": admin.firestore.FieldValue.increment(-cost.iron),
      gold: admin.firestore.FieldValue.increment(-cost.gold),
    });
    tx.update(baseRef, {
      hqUpgrade: { targetLevel, startedAt: now, completeAt },
    });

    return { targetLevel, completeAt };
  });
});

// ── completeHqUpgrade ────────────────────────────────────────────
// تقييم كسول — بلا أي cron، نفس فكرة collectConvoy: الجاهزية تُحسب عند
// الاستدعاء (`now >= completeAt`)، لا تُخزَّن كحالة منفصلة.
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
