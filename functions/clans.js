const admin = require("firebase-admin");

/**
 * حالة العشيرة بعد خروج عضو منها: يُشال من القائمة، وإذا كان القائد تنتقل
 * القيادة لأقدم عضو باقٍ (أول القائمة، لأنها مرتبة بوقت الانضمام). العشيرة
 * الفارغة تُحذف. ترجع null إذا ما كان عضواً أصلاً.
 */
function afterMemberRemoved(data, uid) {
  const members = Array.isArray(data.memberIds) ? data.memberIds : [];
  if (!members.includes(uid)) return null;
  const rest = members.filter((m) => m !== uid);
  if (rest.length === 0) return { remove: true };
  const update = { memberIds: rest };
  if (data.leaderId === uid || !rest.includes(data.leaderId)) update.leaderId = rest[0];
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

module.exports = { afterMemberRemoved, removeFromClans };
