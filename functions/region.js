// منطقة الدوال وطريقة تعريفها.
//
// الدوال بالجيل الثاني (Cloud Run) بالدوحة (me-central1)، جنب قاعدة البيانات
// (Firestore بـme-central2، الدمام) واللاعب بالعراق. الدمام نفسها ما تقبل دوال.
// النسخة الوحدة بالجيل الثاني تخدم أكثر من طلب بنفس الوقت.
// العميل يقرأ نفس المنطقة من lib/core/services/cloud_functions.dart.
//
// المعالجات تبقى بشكل (data, context)، و`context` بيه `auth` و`rawRequest`.
const { onCall, onRequest } = require("firebase-functions/v2/https");
const functions = require("firebase-functions");

const REGION = "me-central1";

const toContext = (request) => ({ auth: request.auth, rawRequest: request.rawRequest });

/** دالة callable عادية. `options` مثل `{secrets: [...]}`. */
const call = (options, handler) =>
  onCall({ region: REGION, ...options }, (request) => handler(request.data, toContext(request)));

/**
 * دالة لعب سريعة: ذاكرة 512MiB (معالج أسرع)، وترد فوراً على طلب التسخين
 * `{warmup: true}` بدون أي قراءة. العميل يسخّن الدوال لما تنفتح اللعبة وكل كم
 * دقيقة، فأول ضغطة ما تنتظر تشغيل الدالة من الصفر.
 */
const gameCall = (handler) =>
  onCall({ region: REGION, memory: "512MiB" }, (request) =>
    request.data && request.data.warmup === true ? { warm: true } : handler(request.data, toContext(request))
  );

/** دالة HTTP عادية. */
const httpRequest = (handler) => onRequest({ region: REGION }, handler);

/**
 * يشتغل لما تنحذف وثيقة: `handler(params, snapshot)`. يبقى بالجيل الأول بأمريكا،
 * لأن مشغّلات الجيل الثاني لازم تكون بمنطقة قاعدة البيانات، والدمام ما تقبل
 * دوال. هو شغل خلفي فالمسافة ما تأثر على اللاعب.
 */
const onDeleted = (document, handler) =>
  functions
    .region("us-central1")
    .firestore.document(document)
    .onDelete((snapshot, context) => handler(context.params, snapshot));

/** يشتغل لما تنكتب وثيقة (إنشاء أو تعديل أو حذف): `handler(params, before, after)`. نفس منطقة [onDeleted]. */
const onWritten = (document, handler) =>
  functions
    .region("us-central1")
    .firestore.document(document)
    .onWrite((change, context) => handler(context.params, change.before, change.after));

/** مهمة مجدولة (`schedule` بصيغة cron بتوقيت بغداد): شغل خلفي بنفس منطقة [onDeleted]. */
const scheduled = (schedule, handler) =>
  functions
    .region("us-central1")
    .pubsub.schedule(schedule)
    .timeZone("Asia/Baghdad")
    .onRun(() => handler());

module.exports = { REGION, call, gameCall, httpRequest, onDeleted, onWritten, scheduled };
