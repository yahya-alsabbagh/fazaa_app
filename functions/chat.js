// الدردشة (المواصفات د28). الرسائل والحضور بقاعدة البيانات الحية (Realtime
// Database ببلجيكا)، والعميل يكتب فيها مباشرة وقواعد database.rules.json
// تحرسها. السيرفر هنا يسوّي ثلاث شغلات بس:
//   1. ينسخ أعضاء كل عشيرة من Firestore للقاعدة الحية، لأن قواعدها ما تقرأ
//      Firestore، وبهذا النسخ تعرف منو يقرأ ويكتب بغرفة العشيرة.
//   2. يمسح الرسائل القديمة كل ليلة حتى ما يكبر التخزين.
//   3. يمسح بيانات اللاعب من القاعدة الحية لما ينحذف حسابه.
const admin = require("firebase-admin");
const { onWritten, scheduled } = require("./region");

const RTDB_URL = "https://fazaa-sspiq-433f2-default-rtdb.europe-west1.firebasedatabase.app";
const rtdb = () => admin.app().database(RTDB_URL);

const DAY = 24 * 3600 * 1000;

/** عمر الرسالة الأقصى حسب نوع الغرفة (بالأيام). */
const KEEP_DAYS = { city_: 3, clan_: 30, dm_: 90 };

/** تحديث القاعدة الحية لعضوية عشيرة: من خرج ينمسح، ومن دخل ينضاف. */
function membershipPatch(clanId, before, after) {
  const patch = {};
  for (const uid of before) {
    if (after.includes(uid)) continue;
    patch[`clanMembers/${clanId}/${uid}`] = null;
    patch[`userClan/${uid}`] = null;
  }
  for (const uid of after) {
    patch[`clanMembers/${clanId}/${uid}`] = true;
    patch[`userClan/${uid}`] = clanId;
  }
  return patch;
}

const memberIdsOf = (snap) => (snap.exists && Array.isArray(snap.get("memberIds")) ? snap.get("memberIds") : []);

exports.syncClanChatMembers = onWritten("clans/{clanId}", async (params, before, after) => {
  const was = memberIdsOf(before);
  const now = memberIdsOf(after);
  if (was.length === now.length && was.every((uid) => now.includes(uid))) return null;
  const patch = membershipPatch(params.clanId, was, now);
  if (Object.keys(patch).length) await rtdb().ref().update(patch);
  return null;
});

/** مفاتيح الغرف بدون محتواها (قراءة سطحية عبر REST)، حتى ما ننزّل كل الرسائل. */
async function roomKeys() {
  const { access_token: token } = await admin.app().options.credential.getAccessToken();
  const res = await fetch(`${RTDB_URL}/rooms.json?shallow=true`, { headers: { Authorization: `Bearer ${token}` } });
  if (!res.ok) throw new Error(`rooms shallow read failed: ${res.status}`);
  return Object.keys((await res.json()) || {});
}

/** يمسح الرسائل الأقدم من عمرها بكل الغرف. ينزّل القديمة بس (فهرس `at`). */
async function pruneRooms() {
  const db = rtdb();
  const now = Date.now();
  let removed = 0;
  for (const key of await roomKeys()) {
    const prefix = Object.keys(KEEP_DAYS).find((p) => key.startsWith(p));
    if (!prefix) continue;
    const cutoff = now - KEEP_DAYS[prefix] * DAY;
    const old = await db.ref(`rooms/${key}/msgs`).orderByChild("at").endAt(cutoff).limitToFirst(2000).once("value");
    const patch = {};
    old.forEach((msg) => { patch[msg.key] = null; });
    const n = Object.keys(patch).length;
    if (n) await db.ref(`rooms/${key}/msgs`).update(patch);
    removed += n;
  }
  return removed;
}

exports.pruneChat = scheduled("30 4 * * *", async () => {
  const removed = await pruneRooms();
  console.log(`[pruneChat] removed ${removed} old messages`);
  return null;
});

/** يمسح كل بيانات اللاعب من القاعدة الحية (يُستدعى من حذف الحساب بـindex.js). */
async function deleteChatUser(uid) {
  const db = rtdb();
  const clan = (await db.ref(`userClan/${uid}`).once("value")).val();
  const patch = {
    [`presence/${uid}`]: null,
    [`settings/${uid}`]: null,
    [`blocks/${uid}`]: null,
    [`dms/${uid}`]: null,
    [`reads/${uid}`]: null,
    [`rate/${uid}`]: null,
    [`userClan/${uid}`]: null,
  };
  if (clan) patch[`clanMembers/${clan}/${uid}`] = null;
  await db.ref().update(patch);
}

module.exports = {
  syncClanChatMembers: exports.syncClanChatMembers,
  pruneChat: exports.pruneChat,
  deleteChatUser,
  membershipPatch,
  RTDB_URL,
};
