const functions = require("firebase-functions");
const { onDeleted } = require("./region");
const admin = require("firebase-admin");

admin.initializeApp();

// التحقق من رقم الهاتف عبر واتساب + فحص وجود الحساب. راجع auth.js
Object.assign(exports, require("./auth"));

// Server-side replacement for the old client-side "garbage collector":
// when a user's Firestore profile doc is deleted, delete every territory
// they owned. Runs with Admin SDK privileges, so it isn't affected by the
// owner-only territory rules in firestore.rules.
exports.cleanupOrphanedTerritories = onDeleted("users/{uid}", async (params) => {
    const uid = params.uid;
    const db = admin.firestore();

    const orphaned = await db.collection("territories").where("ownerId", "==", uid).get();
    if (orphaned.empty) return null;

    const batch = db.batch();
    orphaned.forEach((doc) => batch.delete(doc.ref));
    await batch.commit();

    console.log(`[cleanupOrphanedTerritories] Deleted ${orphaned.size} territories for deleted user ${uid}`);
    return null;
  });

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
