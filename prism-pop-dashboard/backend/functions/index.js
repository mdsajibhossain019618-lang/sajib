// Real push sender. Dashboard queues docs in prism_pop_events with
// type='notification_queue', status='queued'. This function (server
// side, no secret in any APK) collects FCM tokens the games reported
// in their events and sends the push, then marks the queue doc.
const {onDocumentCreated} = require("firebase-functions/v2/firestore");
const admin = require("firebase-admin");
admin.initializeApp();
const db = admin.firestore();

exports.sendQueuedNotification = onDocumentCreated(
  "prism_pop_events/{docId}", async (event) => {
    const snap = event.data;
    const q = snap.data();
    if (!q || q.type !== "notification_queue" || q.status !== "queued") return;
    const app = q.app || "prism_pop";
    const title = q.title || "Abar khelen!";
    const body = q.body || q.message || "";
    // Tokens reported by game events for this app (latest per device).
    const ev = await db.collection("prism_pop_events")
      .where("app", "==", app).limit(5000).get();
    const byDevice = new Map();
    ev.forEach((d) => {
      const e = d.data();
      const token = e.fcmToken || e.token;
      if (!token) return;
      if (q.targetDeviceId && e.deviceId !== q.targetDeviceId) return;
      byDevice.set(e.deviceId || token, token);
    });
    const tokens = [...byDevice.values()];
    if (!tokens.length) {
      await snap.ref.update({status: "no_tokens", sentCount: 0});
      return;
    }
    const res = await admin.messaging().sendEachForMulticast({
      tokens, notification: {title, body},
      data: {app, score: String(q.score ?? ""), level: String(q.level ?? "")},
    });
    await snap.ref.update({
      status: res.successCount ? "sent" : "failed",
      sentCount: res.successCount, failCount: res.failureCount,
    });
  });
