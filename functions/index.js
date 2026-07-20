const functions = require("firebase-functions");
const admin = require("firebase-admin");
const axios = require("axios");
const cors = require("cors")({ origin: true });

admin.initializeApp();

exports.checkUserExists = functions.https.onRequest((req, res) => {
  cors(req, res, async () => {
    if (req.method !== "POST") {
      return res.status(405).send("Method Not Allowed");
    }

    const { email } = req.body;
    if (!email) {
      return res.status(400).send("Missing email");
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

exports.sendWhatsAppOtp = functions.https.onRequest((req, res) => {
  cors(req, res, async () => {
    // Only allow POST
    if (req.method !== "POST") {
      return res.status(405).send("Method Not Allowed");
    }

    const { recipient, message } = req.body;

    if (!recipient || !message) {
      return res.status(400).send("Missing recipient or message");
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
            "Authorization": "Bearer 375|KPt4k3xKUhMEbOmjhegXL2h0fvBCxFL6TfSiaEq27cbffade",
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
