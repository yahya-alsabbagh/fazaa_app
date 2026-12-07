// حدود حساب الضيف — راجع docs/guest_mode.md.
// الضيف = أي حساب بلا claim `phoneVerified` (يضعها verifyPhoneOtp وحده بعد
// التحقق من رقم الهاتف)، سواء دخل كمجهول أو أنشأ حساباً بطريقة أخرى.
//
// هذا الملف لا يُستورد من index.js مباشرة، فلا شيء هنا يُعامَل كدالة للنشر.

const functions = require("firebase-functions");

function isGuest(context) {
  return !context.auth || context.auth.token.phoneVerified !== true;
}

// يقرأ حداً رقمياً للضيف من game_core_config — بلا قيمة افتراضية بالكود.
function guestLimit(config, key) {
  const value = config[key];
  if (typeof value !== "number") {
    throw new functions.https.HttpsError("failed-precondition", `${key} غير موجود بإعدادات اللعبة`);
  }
  return value;
}

const REGISTER_HINT = "سجّل برقم هاتفك لفتحها، وتقدمك يبقى محفوظاً.";

module.exports = { isGuest, guestLimit, REGISTER_HINT };
