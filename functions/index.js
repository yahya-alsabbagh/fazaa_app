const functions = require("firebase-functions");
const admin = require("firebase-admin");
const axios = require("axios");
const cors = require("cors")({ origin: true });

admin.initializeApp();

const WHATSAPP_GATEWAY_SECRET = "WHATSAPP_GATEWAY_TOKEN";

// Generic cooldown: returns true iff the last call for this (collection, key)
// was more than minIntervalMs ago, and records this call as the new "last".
// Backs both the OTP-send limit (keyed by phone) and the enumeration guard
// on checkUserExists (keyed by caller IP).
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

exports.checkUserExists = functions.https.onRequest((req, res) => {
  cors(req, res, async () => {
    if (req.method !== "POST") {
      return res.status(405).send("Method Not Allowed");
    }

    const { email } = req.body;
    if (!email || typeof email !== "string") {
      return res.status(400).send("Missing email");
    }

    // This endpoint exists to work around Firebase's email-enumeration
    // protection for our own login flow, so it's an enumeration oracle by
    // design — throttle per caller IP to make bulk scanning impractical.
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
      await admin.auth().getUserByEmail(email);
      // If no error is thrown, the user exists
      return res.status(200).json({ exists: true });
    } catch (error) {
      if (error.code === 'auth/user-not-found') {
        return res.status(200).json({ exists: false });
      }
      return res.status(500).json({ error: error.message });
    }
  });
});

exports.sendWhatsAppOtp = functions
  .runWith({ secrets: [WHATSAPP_GATEWAY_SECRET] })
  .https.onRequest((req, res) => {
    cors(req, res, async () => {
      // Only allow POST
      if (req.method !== "POST") {
        return res.status(405).send("Method Not Allowed");
      }

      const { recipient, message } = req.body;

      if (!recipient || !message) {
        return res.status(400).send("Missing recipient or message");
      }

      // Recipient must be a bare phone number (no '+', spaces, etc — matches
      // how phone_auth_dialog.dart formats it before calling this endpoint).
      if (typeof recipient !== "string" || !/^[0-9]{8,15}$/.test(recipient)) {
        return res.status(400).json({ error: "Invalid recipient format" });
      }
      // The OTP code is always a 6-digit string — reject anything else so
      // this endpoint can't be repurposed to relay arbitrary WhatsApp text.
      if (typeof message !== "string" || !/^[0-9]{6}$/.test(message)) {
        return res.status(400).json({ error: "Invalid message" });
      }

      // Rate limit: at most one OTP per phone number every 60 seconds, so a
      // single caller can't spam this (paid) endpoint against one number or
      // run up the gateway bill.
      try {
        const allowed = await throttle("otp_throttle", recipient, 60000);
        if (!allowed) {
          return res.status(429).json({ error: "Please wait before requesting another code" });
        }
      } catch (e) {
        console.error("[sendWhatsAppOtp] Throttle check failed:", e);
        return res.status(500).json({ error: "Failed to process request" });
      }

      try {
        const response = await axios.post(
          "https://gateway.standingtech.com/api/v4/sms/send",
          {
            recipient: recipient,
            sender_id: "Mally",
            type: "whatsapp",
            message: message,
            lang: "en",
          },
          {
            headers: {
              "Authorization": `Bearer ${process.env[WHATSAPP_GATEWAY_SECRET]}`,
              "Content-Type": "application/json",
              "Accept": "application/json",
            },
          }
        );

        return res.status(200).json(response.data);
      } catch (error) {
        console.error("Error sending WhatsApp message:", error.response ? error.response.data : error.message);
        return res.status(500).json({ error: "Failed to send message" });
      }
    });
  });

// Server-side replacement for the old client-side "garbage collector":
// when a user's Firestore profile doc is deleted, delete every territory
// they owned. Runs with Admin SDK privileges, so it isn't affected by the
// owner-only territory rules in firestore.rules.
exports.cleanupOrphanedTerritories = functions.firestore
  .document("users/{uid}")
  .onDelete(async (_snapshot, context) => {
    const uid = context.params.uid;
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
