const functions = require("firebase-functions");
const { onDeleted } = require("./region");
const admin = require("firebase-admin");

admin.initializeApp();

// التحقق من رقم الهاتف عبر واتساب + فحص وجود الحساب. راجع auth.js
Object.assign(exports, require("./auth"));

// حذف وثيقة اللاعب (users/{uid}) يحذف كل بياناته التابعة، أياً كانت الأداة
// التي حذفته (اللعبة أو لوحة التحكم): أقاليمه القديمة، وقاعدته، وجيشه،
// وعرباته، ومسيراته، والمجموعات الفرعية تحت وثيقته (تقارير المعارك، والعدّادات،
// والرسائل)، وبياناته بالدردشة، ويخرجه من عشيرته. يعمل بصلاحيات السيرفر فلا تقيّده قواعد الأمان.
exports.cleanupOrphanedTerritories = onDeleted("users/{uid}", async (params) => {
    const uid = params.uid;
    const db = admin.firestore();
    const owned = async (collection) => {
      const snap = await db.collection(collection).where("ownerId", "==", uid).get();
      await Promise.all(snap.docs.map((d) => d.ref.delete()));
      return snap.size;
    };

    const [territories, convoys, marches] = await Promise.all([
      owned("territories"), owned("convoys"), owned("marches"),
    ]);
    await Promise.all([
      db.collection("playerBases").doc(uid).delete(),
      db.collection("armies").doc(uid).delete(),
      db.recursiveDelete(db.collection("users").doc(uid)),
      require("./chat").deleteChatUser(uid),
      require("./clans").removeFromClans(uid),
    ]);
    console.log(`[cleanupOrphanedTerritories] ${uid}: ${territories} territories, ${convoys} convoys, ${marches} marches, base, army, subcollections, chat data and clan membership removed`);
    return null;
  });

// الدردشة: نسخ أعضاء العشائر للقاعدة الحية، ومسح الرسائل القديمة. راجع chat.js
const chat = require("./chat");
exports.syncClanChatMembers = chat.syncClanChatMembers;
exports.pruneChat = chat.pruneChat;

// Layer B — نظام الموارد العادية (المرحلة 1: عرض + عربة). راجع resources.js
Object.assign(exports, require("./resources"));

// Layer A — ترقية مركز القيادة بالموارد. راجع base.js
Object.assign(exports, require("./base"));

// المباني العامة (الثكنة وما بعدها) — كل مبنى سطر بالإعدادات. راجع buildings.js
Object.assign(exports, require("./buildings"));

// تدريب القوات. راجع army.js
Object.assign(exports, require("./army"));

// مباني الإنتاج (محطة الطاقة، المصهر). راجع production.js
Object.assign(exports, require("./production"));

// الأبراج الدفاعية وتقنيتها. راجع towers.js
Object.assign(exports, require("./towers"));

// الهجوم على القواعد والمعارك وتقاريرها. راجع marches.js وbattle.js
Object.assign(exports, require("./marches"));
