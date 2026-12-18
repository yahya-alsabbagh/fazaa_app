const admin = require("firebase-admin");

/** سقف النواب (المواصفات 14.2). */
const MAX_DEPUTIES = 3;

/**
 * حالة العشيرة بعد خروج عضو منها: يُشال من الأعضاء ومن النواب. إذا كان القائد
 * تنتقل القيادة لأول نائب (أقدمهم تعييناً)، وإذا ما بيها نائب فلأقدم عضو باقٍ.
 * العشيرة الفارغة تُحذف. ترجع null إذا ما كان عضواً أصلاً.
 */
function afterMemberRemoved(data, uid) {
  const members = Array.isArray(data.memberIds) ? data.memberIds : [];
  if (!members.includes(uid)) return null;
  const rest = members.filter((m) => m !== uid);
  if (rest.length === 0) return { remove: true };
  let deputies = (Array.isArray(data.deputyIds) ? data.deputyIds : [])
    .filter((d) => d !== uid && rest.includes(d));
  const update = { memberIds: rest };
  let leader = data.leaderId;
  if (leader === uid || !rest.includes(leader)) {
    leader = deputies.length > 0 ? deputies[0] : rest[0];
    update.leaderId = leader;
  }
  deputies = deputies.filter((d) => d !== leader).slice(0, MAX_DEPUTIES);
  if (Array.isArray(data.deputyIds) || deputies.length > 0) update.deputyIds = deputies;
  return { remove: false, update };
}

/** يشيل اللاعب من كل عشيرة هو بيها (يُستدعى من حذف الحساب). */
async function removeFromClans(uid) {
  const db = admin.firestore();
  const snap = await db.collection("clans").where("memberIds", "array-contains", uid).get();
  for (const doc of snap.docs) {
    await db.runTransaction(async (tx) => {
      const fresh = await tx.get(doc.ref);
      if (!fresh.exists) return;
      const next = afterMemberRemoved(fresh.data(), uid);
      if (!next) return;
      if (next.remove) tx.delete(doc.ref);
      else tx.update(doc.ref, next.update);
    });
  }
  return snap.size;
}

module.exports = { afterMemberRemoved, removeFromClans, MAX_DEPUTIES };
