# نظام تسجيل الدخول والتحقق من رقم الهاتف

مطابق للمواصفات 20.1 و1.3 (السيرفر هو السلطة). الكود في `functions/auth.js` و`lib/features/auth/phone_auth_dialog.dart`.

## الهوية
- الحساب = بريد داخلي `9647XXXXXXXXX@fazaa.game` + رمز سري يختاره اللاعب.
- الأرقام المقبولة: موبايل عراقي فقط. أي صيغة شائعة (`07…`، `+964…`، `00964…`) تتحول لـ `9647XXXXXXXXX` بنفس القاعدة بالعميل والسيرفر (`normalizeIraqiMobile`).
- الحساب الموثَّق يحمل custom claim `phoneVerified: true`، والسيرفر وحده يضعها.

## التدفق
1. **دخول**: رقم + رمز سري → `signInWithEmailAndPassword`. إذا الحساب بلا `phoneVerified`، الجهاز يرجع لوضع الضيف ويمر اللاعب على التحقق.
2. **حساب جديد**: فشل الدخول → `checkUserExists` (يعتبر الحساب غير الموثَّق غير موجود) → `requestPhoneOtp`.
3. **نسيت الرمز السري**: زر بنافذة الدخول → `requestPhoneOtp` → كود + رمز سري جديد.
4. **التأكيد**: `verifyPhoneOtp(phone, code, password)` → السيرفر ينشئ الحساب (أو يرقّي حساب الضيف المستدعي نفسه فيبقى تقدمه — راجع [guest_mode.md](guest_mode.md)) أو يعيّن الرمز السري الجديد (ويخرج كل الجلسات القديمة بـ `revokeRefreshTokens`)، يضع `phoneVerified`، ويرجّع Custom Token → `signInWithCustomToken`.

## السيرفر
| الدالة | النوع | الدور |
|---|---|---|
| `requestPhoneOtp` | callable | يولّد كود 6 أرقام (`crypto.randomInt`)، يخزّن HMAC-SHA256 له مع salt بـ `otp_requests/{phone}`، ويرسله عبر بوابة StandingTech (واتساب). الكود لا يرجع للعميل. |
| `verifyPhoneOtp` | callable | يقارن الكود (`timingSafeEqual`) داخل معاملة تزيد عداد المحاولات أولاً. |
| `checkUserExists` | https | هل للبريد الداخلي حساب موثَّق؟ مهلة 2 ثانية لكل IP (`enum_throttle`). |

- **الأسرار**: `WHATSAPP_GATEWAY_TOKEN` (البوابة)، `OTP_HASH_PEPPER` (مفتاح HMAC — من يقرأ Firestore لا يستطيع استرجاع الكود).
- **Custom Token** يتطلب دور `roles/iam.serviceAccountTokenCreator` لحساب الخدمة `fazaa-sspiq-433f2@appspot.gserviceaccount.com` على نفسه.
- **البيانات**: `otp_requests` و`otp_counters` و`enum_throttle` للسيرفر فقط (قواعد Firestore ترفض أي وصول من العميل). الكود المنتهي أو المستنفد يُبطل (`codeHash: null`) مع إبقاء `lastSentAt` حتى تبقى مهلة إعادة الإرسال.

## الإعدادات (`config/game_core_config`)
| المفتاح | القيمة الحالية | المعنى |
|---|---|---|
| `otpTtlMinutes` | 5 | صلاحية الكود |
| `otpMaxAttempts` | 5 | محاولات لكل كود |
| `otpResendCooldownSeconds` | 60 | المهلة بين طلبين لنفس الرقم |
| `otpMaxSendsPerPhonePerDay` | 5 | رموز لكل رقم باليوم (توقيت بغداد) |
| `otpMaxSendsPerIpPerHour` | 10 | رموز لكل IP بالساعة (IP يُخزَّن كـ hash) |
| `otpGlobalDailyCap` | 1000 | سقف يومي عام لكل اللعبة (حماية رصيد البوابة) |
| `authPasswordMinLength` | 6 | أقل طول للرمز السري |

أي مفتاح ناقص → الدالتان ترفضان بـ `failed-precondition` (لا قيم افتراضية بالكود).
