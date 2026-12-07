// التحقق من رقم الهاتف عبر واتساب (المواصفات 20.1 + 1.3: السيرفر هو السلطة).
//
// التسلسل:
//   1. requestPhoneOtp: السيرفر يولّد الكود ويخزّن HMAC له فقط (لا الكود
//      نفسه) بصلاحية محدودة، ويرسله عبر بوابة واتساب. الكود لا يرجع للعميل.
//   2. verifyPhoneOtp: السيرفر يقارن الكود، وإذا صح ينشئ الحساب (أو يعيّن
//      رمزاً سرياً جديداً لحساب موجود — "نسيت الرمز السري")، يضع علامة
//      phoneVerified، ويرجّع Custom Token يسجّل به العميل الدخول.
//
// كل الأرقام (الصلاحية، المحاولات، حدود الإرسال، طول الرمز السري) تُقرأ من
// config/game_core_config. البيانات بـ otp_requests وotp_counters للسيرفر
// فقط (لا قاعدة Firestore تسمح للعميل بقراءتها أو كتابتها).

const functions = require("firebase-functions");
const admin = require("firebase-admin");
const axios = require("axios");
const crypto = require("crypto");
const cors = require("cors")({ origin: true });

const WHATSAPP_GATEWAY_SECRET = "WHATSAPP_GATEWAY_TOKEN";
// مفتاح سري لـ HMAC الكود: حتى من يقرأ Firestore لا يستطيع استرجاع الكود
// بتجربة المليون احتمال بلا هذا المفتاح.
const OTP_HASH_PEPPER_SECRET = "OTP_HASH_PEPPER";

const WHATSAPP_GATEWAY_URL = "https://gateway.standingtech.com/api/v4/sms/send";
const WHATSAPP_SENDER_ID = "Mally"; // يُستبدل باسم مرسل خاص بفزعة لاحقاً
const INTERNAL_EMAIL_DOMAIN = "fazaa.game";

const OTP_CONFIG_KEYS = [
  "otpTtlMinutes",
  "otpMaxAttempts",
  "otpResendCooldownSeconds",
  "otpMaxSendsPerPhonePerDay",
  "otpMaxSendsPerIpPerHour",
  "otpGlobalDailyCap",
  "authPasswordMinLength",
];

// يقبل أي صيغة شائعة لرقم موبايل عراقي (07xx، 7xx، 9647xx، +9647xx،
// 009647xx) ويرجّعها بصيغة موحّدة "9647XXXXXXXXX"، أو null لأي رقم آخر.
// حالياً الأرقام العراقية فقط (قرار صاحب المشروع، 2026-12-06).
function normalizeIraqiMobile(raw) {
  if (typeof raw !== "string") return null;
  let digits = raw.replace(/[\s\-()]/g, "");
  if (digits.startsWith("+")) digits = digits.slice(1);
  else if (digits.startsWith("00")) digits = digits.slice(2);
  if (digits.startsWith("964")) digits = digits.slice(3);
  if (digits.startsWith("0")) digits = digits.slice(1);
  if (!/^7[0-9]{9}$/.test(digits)) return null;
  return `964${digits}`;
}

function internalEmailFor(phone) {
  return `${phone}@${INTERNAL_EMAIL_DOMAIN}`;
}

function hmacOtp(code, salt) {
  return crypto
    .createHmac("sha256", process.env[OTP_HASH_PEPPER_SECRET])
    .update(`${salt}:${code}`)
    .digest("hex");
}

function hexEquals(a, b) {
  const bufA = Buffer.from(a, "hex");
  const bufB = Buffer.from(b, "hex");
  return bufA.length === bufB.length && crypto.timingSafeEqual(bufA, bufB);
}

// مفتاح اليوم بتوقيت بغداد (UTC+3 ثابت) — نفس دالة resources.js.
function getBaghdadDayKey(date = new Date()) {
  const baghdad = new Date(date.getTime() + 3 * 3600 * 1000);
  return baghdad.toISOString().slice(0, 10);
}

function getHourKey(date = new Date()) {
  return date.toISOString().slice(0, 13); // "YYYY-MM-DDTHH"
}

async function getOtpConfig() {
  const snap = await admin.firestore().collection("config").doc("game_core_config").get();
  const config = snap.exists ? snap.data() : {};
  for (const key of OTP_CONFIG_KEYS) {
    if (typeof config[key] !== "number" || !(config[key] > 0)) {
      console.error(`[auth] game_core_config.${key} ناقص أو غير صالح`);
      throw new functions.https.HttpsError("failed-precondition", "خدمة التحقق غير مهيأة حالياً.");
    }
  }
  return config;
}

exports.requestPhoneOtp = functions
  .runWith({ secrets: [WHATSAPP_GATEWAY_SECRET, OTP_HASH_PEPPER_SECRET] })
  .https.onCall(async (data, context) => {
    const phone = normalizeIraqiMobile(data && data.phone);
    if (!phone) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "رقم الهاتف غير صحيح. يُقبل رقم موبايل عراقي فقط (07xxxxxxxxx)."
      );
    }

    const config = await getOtpConfig();
    const db = admin.firestore();
    const now = new Date();
    const nowMs = now.getTime();

    // عنوان IP يُخزَّن كـ hash فقط، لا كقيمة خام.
    const ip = (context.rawRequest && context.rawRequest.ip) || "unknown";
    const ipKey = crypto.createHash("sha256").update(ip).digest("hex").slice(0, 32);
    const dayKey = getBaghdadDayKey(now);

    const otpRef = db.collection("otp_requests").doc(phone);
    const phoneCounterRef = db.collection("otp_counters").doc(`phone_${phone}_${dayKey}`);
    const ipCounterRef = db.collection("otp_counters").doc(`ip_${ipKey}_${getHourKey(now)}`);
    const globalCounterRef = db.collection("otp_counters").doc(`global_${dayKey}`);

    const code = String(crypto.randomInt(0, 1000000)).padStart(6, "0");
    const salt = crypto.randomBytes(16).toString("hex");

    await db.runTransaction(async (tx) => {
      const [otpSnap, phoneSnap, ipSnap, globalSnap] = await tx.getAll(
        otpRef, phoneCounterRef, ipCounterRef, globalCounterRef
      );
      const countOf = (snap) => (snap.exists ? snap.data().count || 0 : 0);

      const lastSentAt = otpSnap.exists ? otpSnap.data().lastSentAt || 0 : 0;
      const waitMs = config.otpResendCooldownSeconds * 1000 - (nowMs - lastSentAt);
      if (waitMs > 0) {
        const retryAfterSeconds = Math.ceil(waitMs / 1000);
        throw new functions.https.HttpsError(
          "resource-exhausted",
          `انتظر ${retryAfterSeconds} ثانية قبل طلب رمز جديد.`,
          { retryAfterSeconds }
        );
      }
      if (countOf(phoneSnap) >= config.otpMaxSendsPerPhonePerDay) {
        throw new functions.https.HttpsError(
          "resource-exhausted",
          "تجاوزت عدد الرموز المسموح لهذا الرقم اليوم. حاول غداً."
        );
      }
      if (countOf(ipSnap) >= config.otpMaxSendsPerIpPerHour) {
        throw new functions.https.HttpsError(
          "resource-exhausted",
          "طلبات كثيرة من هذا الجهاز. حاول بعد ساعة."
        );
      }
      if (countOf(globalSnap) >= config.otpGlobalDailyCap) {
        console.error(`[requestPhoneOtp] بلغ السقف اليومي العام (${config.otpGlobalDailyCap})`);
        throw new functions.https.HttpsError(
          "unavailable",
          "خدمة التحقق مشغولة حالياً. حاول لاحقاً."
        );
      }

      tx.set(otpRef, {
        codeHash: hmacOtp(code, salt),
        salt,
        attempts: 0,
        expiresAt: nowMs + config.otpTtlMinutes * 60 * 1000,
        lastSentAt: nowMs,
      });
      const increment = { count: admin.firestore.FieldValue.increment(1) };
      tx.set(phoneCounterRef, increment, { merge: true });
      tx.set(ipCounterRef, increment, { merge: true });
      tx.set(globalCounterRef, increment, { merge: true });
    });

    try {
      const response = await axios.post(
        WHATSAPP_GATEWAY_URL,
        {
          recipient: phone,
          sender_id: WHATSAPP_SENDER_ID,
          type: "whatsapp",
          message: code,
          lang: "en",
        },
        {
          headers: {
            "Authorization": `Bearer ${process.env[WHATSAPP_GATEWAY_SECRET]}`,
            "Content-Type": "application/json",
            "Accept": "application/json",
          },
          timeout: 15000,
        }
      );
      const status = response.data && response.data.status;
      if (typeof status === "string" && status.toLowerCase() === "error") {
        throw new Error(JSON.stringify(response.data));
      }
    } catch (error) {
      console.error(
        "[requestPhoneOtp] فشل الإرسال عبر واتساب:",
        error.response ? error.response.data : error.message
      );
      // الكود لم يصل لأحد — نلغيه ونسمح بإعادة المحاولة فوراً.
      await otpRef.delete().catch(() => {});
      throw new functions.https.HttpsError(
        "unavailable",
        "تعذّر إرسال الرمز عبر واتساب. تأكد من الرقم وحاول مجدداً."
      );
    }

    return {
      sent: true,
      expiresInSeconds: config.otpTtlMinutes * 60,
      resendAfterSeconds: config.otpResendCooldownSeconds,
    };
  });

// uid الضيف المجهول الذي يستدعي التحقق، إذا كان حساباً مجهولاً صافياً (بلا
// بريد ولا أي مزوّد دخول) — يُرقّى هو نفسه لحساب الهاتف فيبقى نفس الـuid وكل
// بياناته (القاعدة، الموارد، العربات...) بلا أي نقل.
async function upgradableGuestUid(context) {
  if (!context.auth || context.auth.token.firebase?.sign_in_provider !== "anonymous") return null;
  const guest = await admin.auth().getUser(context.auth.uid);
  if (guest.email || guest.providerData.length > 0) return null;
  return guest.uid;
}

exports.verifyPhoneOtp = functions
  .runWith({ secrets: [OTP_HASH_PEPPER_SECRET] })
  .https.onCall(async (data, context) => {
    const phone = normalizeIraqiMobile(data && data.phone);
    const code = typeof (data && data.code) === "string" ? data.code.trim() : "";
    const password = data && data.password;

    if (!phone) {
      throw new functions.https.HttpsError("invalid-argument", "رقم الهاتف غير صحيح.");
    }
    if (!/^[0-9]{6}$/.test(code)) {
      throw new functions.https.HttpsError("invalid-argument", "رمز التحقق يتكون من 6 أرقام.");
    }

    const config = await getOtpConfig();
    if (typeof password !== "string" || password.length < config.authPasswordMinLength || password.length > 128) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        `الرمز السري يجب أن يكون ${config.authPasswordMinLength} خانات على الأقل.`
      );
    }

    const db = admin.firestore();
    const otpRef = db.collection("otp_requests").doc(phone);

    // عداد المحاولات يُحدَّث داخل نفس المعاملة قبل إرجاع النتيجة، فلا يمكن
    // تجاوز الحد بطلبات متوازية. عند الانتهاء أو استنفاد المحاولات يُبطل
    // الكود (codeHash = null) مع إبقاء lastSentAt حتى تبقى مهلة إعادة الإرسال.
    const result = await db.runTransaction(async (tx) => {
      const snap = await tx.get(otpRef);
      const otp = snap.exists ? snap.data() : null;
      if (!otp || !otp.codeHash) return { status: "missing" };
      if (Date.now() > otp.expiresAt) {
        tx.update(otpRef, { codeHash: null });
        return { status: "expired" };
      }
      if (otp.attempts >= config.otpMaxAttempts) {
        tx.update(otpRef, { codeHash: null });
        return { status: "locked" };
      }
      if (hexEquals(hmacOtp(code, otp.salt), otp.codeHash)) {
        tx.delete(otpRef);
        return { status: "ok" };
      }
      const attempts = otp.attempts + 1;
      tx.update(otpRef, attempts >= config.otpMaxAttempts ? { attempts, codeHash: null } : { attempts });
      return { status: "wrong", remaining: config.otpMaxAttempts - attempts };
    });

    switch (result.status) {
      case "missing":
        throw new functions.https.HttpsError("not-found", "لا يوجد رمز فعّال لهذا الرقم. اطلب رمزاً جديداً.");
      case "expired":
        throw new functions.https.HttpsError("deadline-exceeded", "انتهت صلاحية الرمز. اطلب رمزاً جديداً.");
      case "locked":
        throw new functions.https.HttpsError("resource-exhausted", "استنفدت المحاولات. اطلب رمزاً جديداً.");
      case "wrong":
        throw new functions.https.HttpsError(
          "permission-denied",
          result.remaining > 0
            ? `رمز التحقق غير صحيح. باقي ${result.remaining} محاولات.`
            : "رمز التحقق غير صحيح. استنفدت المحاولات، اطلب رمزاً جديداً.",
          { remainingAttempts: result.remaining }
        );
    }

    // الرقم موثَّق الآن. حساب موجود = تعيين رمز سري جديد ("نسيت الرمز
    // السري"، أو استرداد صاحب الرقم الحقيقي لحساب أُنشئ بلا توثيق)، مع
    // إخراج كل الجلسات القديمة. حساب غير موجود = ترقية حساب الضيف المستدعي
    // نفسه (يحتفظ بتقدمه)، أو إنشاء حساب جديد إذا لم يكن ضيفاً.
    const email = internalEmailFor(phone);
    let user = null;
    try {
      user = await admin.auth().getUserByEmail(email);
    } catch (error) {
      if (error.code !== "auth/user-not-found") throw error;
    }

    const isNewAccount = user === null;
    let keptGuestProgress = false;
    if (isNewAccount) {
      const guestUid = await upgradableGuestUid(context);
      keptGuestProgress = guestUid !== null;
      user = keptGuestProgress
        ? await admin.auth().updateUser(guestUid, { email, password })
        : await admin.auth().createUser({ email, password });
    } else {
      await admin.auth().updateUser(user.uid, { password });
      await admin.auth().revokeRefreshTokens(user.uid);
    }
    await admin.auth().setCustomUserClaims(user.uid, {
      ...(user.customClaims || {}),
      phoneVerified: true,
    });

    const token = await admin.auth().createCustomToken(user.uid);
    return { token, isNewAccount, keptGuestProgress };
  });

// مهلة عامة: true إذا مر أكثر من minIntervalMs على آخر استدعاء لنفس المفتاح،
// وتسجّل هذا الاستدعاء كآخر استدعاء.
async function throttle(collectionName, key, minIntervalMs) {
  const ref = admin.firestore().collection(collectionName).doc(key);
  const now = Date.now();
  return admin.firestore().runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const lastCallAt = snap.exists ? snap.data().lastCallAt : 0;
    if (now - lastCallAt < minIntervalMs) return false;
    tx.set(ref, { lastCallAt: now });
    return true;
  });
}

// تدفق الدخول يسأل: هل لهذا الرقم حساب موثَّق؟ (حماية تعداد البريد بـ
// Firebase تدمج "مستخدم غير موجود" و"رمز سري خاطئ" بخطأ واحد.) حساب بلا
// علامة phoneVerified يُعامل كغير موجود، فيمر صاحبه على التحقق من جديد.
exports.checkUserExists = functions.https.onRequest((req, res) => {
  cors(req, res, async () => {
    if (req.method !== "POST") {
      return res.status(405).send("Method Not Allowed");
    }

    const { email } = req.body;
    if (!email || typeof email !== "string" || !email.endsWith(`@${INTERNAL_EMAIL_DOMAIN}`)) {
      return res.status(400).send("Missing email");
    }

    // نقطة تعداد بطبيعتها — مهلة لكل IP تجعل المسح الجماعي غير عملي.
    try {
      const allowed = await throttle("enum_throttle", req.ip || "unknown", 2000);
      if (!allowed) {
        return res.status(429).json({ error: "Too many requests" });
      }
    } catch (e) {
      console.error("[checkUserExists] Throttle check failed:", e);
      return res.status(500).json({ error: "Failed to process request" });
    }

    try {
      const user = await admin.auth().getUserByEmail(email);
      const verified = !!(user.customClaims && user.customClaims.phoneVerified);
      return res.status(200).json({ exists: verified });
    } catch (error) {
      if (error.code === "auth/user-not-found") {
        return res.status(200).json({ exists: false });
      }
      console.error("[checkUserExists] lookup failed:", error);
      return res.status(500).json({ error: "Failed to process request" });
    }
  });
});
