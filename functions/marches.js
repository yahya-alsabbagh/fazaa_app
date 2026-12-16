// الهجوم على القواعد (المواصفات 8.3، 8.4، 10، 11). راجع docs/combat.md.
//
// دورة المسيرة (`marches/{marchId}`):
// 1. `sendAttack` يخصم الوحدات من الجيش (تصير في `away.<marchId>`)، ويكتب
//    المسيرة بحالة `outbound` ووقت وصولها، ويجدول مهمة عند الوصول.
// 2. عند الوصول تُحسم المعركة بمحرك battle.js، ويُكتب تقرير للطرفين، وتعود
//    المسيرة بحالة `returning` بمن نجا.
// 3. عند العودة تصير `done`، والناجون ينضمون للجيش (التسوية الكسولة في
//    settleArmy تضمّهم في وقتهم حتى قبل ذلك).
// الخطوتان 2 و3 في `advance`، وهي آمنة للتكرار: تنفّذها مهمة مجدولة
// (`marchTask`) في الوقت المحدد بالضبط، ويستدعيها عميل أحد الطرفين
// (`advanceMarch`) احتياطاً إن تأخرت المهمة.

const functions = require("firebase-functions");
const { onTaskDispatched } = require("firebase-functions/v2/tasks");
const admin = require("firebase-admin");
const { getFunctions } = require("firebase-admin/functions");
const { REGION, gameCall } = require("./region");
const { isGuest, guestLimit, REGISTER_HINT } = require("./guest");
const { distanceMeters } = require("./geo");
const { simulateBattle } = require("./battle");
const {
  getGameCoreConfig,
  requireConfig,
  settleBase,
  settleArmy,
  armyDoc,
  armyCapacity,
  maxArmies,
  shieldState,
} = require("./game_rules");

const TASK_FUNCTION = "marchTask";
const HttpsError = functions.https.HttpsError;

function formatDuration(ms) {
  const minutes = Math.max(1, Math.ceil(ms / 60000));
  if (minutes < 60) return `${minutes} دقيقة`;
  const hours = Math.floor(minutes / 60);
  const rest = minutes % 60;
  return rest ? `${hours} ساعة و${rest} دقيقة` : `${hours} ساعة`;
}

/** يجدول خطوة المسيرة التالية عند [at]. الفشل لا يوقف اللعب: العميل يكمل الخطوة. */
async function scheduleAdvance(marchId, phase, at) {
  try {
    await getFunctions()
      .taskQueue(`locations/${REGION}/functions/${TASK_FUNCTION}`)
      .enqueue({ marchId, phase }, { scheduleTime: new Date(Math.max(at, Date.now()) + 500) });
  } catch (e) {
    console.error(`[marches] تعذّرت جدولة ${marchId}:`, e.message || e);
  }
}

// ── sendAttack ───────────────────────────────────────────────────
// {targetUid, units: {unitId: count}, breakShield?}
exports.sendAttack = gameCall(async (data, context) => {
  if (!context.auth) throw new HttpsError("unauthenticated", "يجب تسجيل الدخول");
  const uid = context.auth.uid;
  const targetUid = data?.targetUid;
  if (typeof targetUid !== "string" || !targetUid) throw new HttpsError("invalid-argument", "targetUid مطلوب");
  if (targetUid === uid) throw new HttpsError("invalid-argument", "ما تكدر تهاجم قاعدتك");
  const requested = {};
  for (const [id, n] of Object.entries(data?.units || {})) {
    if (!Number.isInteger(n) || n < 0) throw new HttpsError("invalid-argument", "أعداد الوحدات غير صالحة");
    if (n > 0) requested[id] = n;
  }
  if (!Object.keys(requested).length) throw new HttpsError("invalid-argument", "اختر وحدات للهجوم");

  const config = await getGameCoreConfig();
  const battle = requireConfig(config.battle, "battle");
  const circuity = requireConfig(config.convoyCircuityFactor, "convoyCircuityFactor");
  const guest = isGuest(context);
  const db = admin.firestore();
  const refs = {
    base: db.collection("playerBases").doc(uid),
    army: db.collection("armies").doc(uid),
    user: db.collection("users").doc(uid),
    targetBase: db.collection("playerBases").doc(targetUid),
    targetUser: db.collection("users").doc(targetUid),
  };
  const marchRef = db.collection("marches").doc();

  const result = await db.runTransaction(async (tx) => {
    const [baseSnap, armySnap, userSnap, targetBaseSnap, targetUserSnap] = await Promise.all(
      [refs.base, refs.army, refs.user, refs.targetBase, refs.targetUser].map((r) => tx.get(r))
    );
    if (!baseSnap.exists) throw new HttpsError("failed-precondition", "يجب بناء قاعدة أولاً");
    if (!targetBaseSnap.exists) throw new HttpsError("not-found", "هذه القاعدة غير موجودة");
    const now = Date.now();
    const userData = userSnap.data() || {};
    const targetUser = targetUserSnap.data() || {};

    if (guest && (userData.attacksLaunched || 0) >= guestLimit(config, "guestMaxAttacks")) {
      throw new HttpsError("failed-precondition", `الضيف يجرّب الهجوم مرة وحدة. ${REGISTER_HINT}`);
    }
    if (userData.clanId && userData.clanId === targetUser.clanId) {
      throw new HttpsError("failed-precondition", "ما تكدر تهاجم واحد من عشيرتك");
    }

    const base = settleBase(baseSnap.data(), now);
    const targetRaw = targetBaseSnap.data();
    const target = settleBase(targetRaw, now);
    const targetShield = shieldState(config, targetRaw, target.hqLevel, now);
    if (targetShield.active) {
      throw new HttpsError(
        "failed-precondition",
        `هذه القاعدة تحت الدرع لمدة ${formatDuration(targetShield.until - now)}`
      );
    }

    const army = settleArmy(armySnap.exists ? armySnap.data() : {}, now);
    if (Object.keys(army.away).length >= maxArmies(config, base.hqLevel)) {
      throw new HttpsError(
        "failed-precondition",
        `كل جيوشك خارج القاعدة (${maxArmies(config, base.hqLevel)}). انتظر رجوع واحد منها`
      );
    }
    let storage = 0;
    let speedKmh = Infinity;
    for (const [id, n] of Object.entries(requested)) {
      const def = config.units?.[id];
      if (!def) throw new HttpsError("not-found", "وحدة غير موجودة");
      if ((army.units[id] || 0) < n) {
        throw new HttpsError("failed-precondition", `عندك ${army.units[id] || 0} فقط من ${def.displayName || id}`);
      }
      storage += n * requireConfig(def.storage, `units.${id}.storage`);
      speedKmh = Math.min(speedKmh, requireConfig(def.speedKmh, `units.${id}.speedKmh`));
    }
    const capacity = armyCapacity(config, base.hqLevel);
    if (storage > capacity) {
      throw new HttpsError("failed-precondition", `سعة الجيش الواحد ${capacity}، واخترت ${storage}`);
    }

    const distanceKm = distanceMeters(baseSnap.data().lat, baseSnap.data().lng, targetRaw.lat, targetRaw.lng) / 1000;
    if (distanceKm > battle.maxAttackDistanceKm) {
      throw new HttpsError("failed-precondition", `الهدف أبعد من ${battle.maxAttackDistanceKm} كم`);
    }
    const travelMs = Math.max(
      battle.minTravelSeconds * 1000,
      Math.round(((distanceKm * circuity) / speedKmh) * 3600000)
    );

    // أي درع للمهاجم يسقط إن هاجم (المواصفات 11.5). العميل ينبّه قبل الإرسال.
    const ownShield = shieldState(config, baseSnap.data(), base.hqLevel, now);
    if (ownShield.active && data?.breakShield !== true) {
      throw new HttpsError("failed-precondition", "هجومك يلغي درعك", { code: "breaksShield", until: ownShield.until });
    }

    for (const [id, n] of Object.entries(requested)) {
      army.units[id] -= n;
      if (army.units[id] === 0) delete army.units[id];
    }
    army.away[marchRef.id] = { units: requested, back: null };

    const arriveAt = now + travelMs;
    tx.set(marchRef, {
      ownerId: uid,
      ownerName: baseSnap.data().playerName || "لاعب",
      targetUid,
      targetName: targetRaw.playerName || "لاعب",
      from: { lat: baseSnap.data().lat, lng: baseSnap.data().lng },
      to: { lat: targetRaw.lat, lng: targetRaw.lng },
      units: requested,
      speedKmh,
      distanceKm: Math.round(distanceKm * 100) / 100,
      departAt: now,
      arriveAt,
      returnAt: null,
      status: "outbound",
    });
    tx.set(refs.army, armyDoc(army, now));
    tx.set(refs.user, { attacksLaunched: admin.firestore.FieldValue.increment(1) }, { merge: true });
    const basePatch = { ...base.patch };
    if (ownShield.active) {
      basePatch.newbieShieldBroken = true;
      basePatch.shieldUntil = 0;
    }
    if (Object.keys(basePatch).length) tx.update(refs.base, basePatch);
    return { marchId: marchRef.id, arriveAt, travelMs, shieldBroken: ownShield.active };
  });

  await scheduleAdvance(result.marchId, "arrive", result.arriveAt);
  return result;
});

// ── الحسم والعودة ────────────────────────────────────────────────
function scaled(units, fraction) {
  const out = {};
  for (const [id, n] of Object.entries(units)) {
    const k = Math.round(n * fraction);
    if (k > 0) out[id] = k;
  }
  return out;
}

/** يحسم المعركة لمسيرة وصلت. يرجع وقت العودة. */
async function resolveArrival(db, config, marchRef) {
  const battle = config.battle;
  return db.runTransaction(async (tx) => {
    const marchSnap = await tx.get(marchRef);
    const m = marchSnap.data();
    const now = Date.now();
    if (!m || m.status !== "outbound" || now < m.arriveAt) return null;

    const refs = {
      attBase: db.collection("playerBases").doc(m.ownerId),
      attArmy: db.collection("armies").doc(m.ownerId),
      defBase: db.collection("playerBases").doc(m.targetUid),
      defArmy: db.collection("armies").doc(m.targetUid),
    };
    const [attBaseSnap, attArmySnap, defBaseSnap, defArmySnap] = await Promise.all(
      Object.values(refs).map((r) => tx.get(r))
    );

    const travelMs = m.arriveAt - m.departAt;
    const returnAt = now + travelMs;
    const attArmy = settleArmy(attArmySnap.data() || {}, now);
    const attLevel = attBaseSnap.exists ? settleBase(attBaseSnap.data(), now).hqLevel : 1;
    const reportRef = db.collection("users").doc(m.ownerId).collection("battleReports").doc();
    const report = {
      marchId: marchRef.id,
      at: now,
      attacker: { uid: m.ownerId, name: m.ownerName, level: attLevel },
      defender: { uid: m.targetUid, name: m.targetName },
      seen: false,
    };

    // الهدف اختفى أو صار تحت الدرع أثناء المسير: يعود الجيش كاملاً بلا معركة.
    const defRaw = defBaseSnap.data();
    const defBase = defRaw ? settleBase(defRaw, now) : null;
    const defShield = defRaw ? shieldState(config, defRaw, defBase.hqLevel, now) : { active: false };
    if (!defRaw || defShield.active) {
      attArmy.away[marchRef.id] = { units: m.units, back: returnAt };
      tx.set(refs.attArmy, armyDoc(attArmy, now));
      tx.update(marchRef, { status: "returning", returnAt, outcome: defRaw ? "shielded" : "noTarget", reportId: reportRef.id });
      tx.set(reportRef, {
        ...report,
        side: "attacker",
        outcome: defRaw ? "shielded" : "noTarget",
        attacker: { ...report.attacker, units: Object.fromEntries(Object.entries(m.units).map(([id, n]) => [id, { sent: n, lost: 0, survived: n }])) },
      });
      return returnAt;
    }

    const defArmy = settleArmy(defArmySnap.data() || {}, now);
    const towers = Object.entries(defBase.towers)
      .filter(([, t]) => (t.completeAt || 0) <= now)
      .map(([slot, t]) => ({ slot, type: t.type, tech: defBase.towerTech[t.type] || 1 }));
    const r = simulateBattle({
      attackerUnits: m.units,
      defenderUnits: defArmy.units,
      towers,
      attackerLevel: attLevel,
      defenderLevel: defBase.hqLevel,
      config,
    });

    // المهاجم: الناجون يعودون، والقتلى يُفقدون.
    const survivors = {};
    for (const [id, s] of Object.entries(r.attacker)) if (s.survived > 0) survivors[id] = s.survived;
    const anySurvived = Object.keys(survivors).length > 0;
    if (anySurvived) attArmy.away[marchRef.id] = { units: survivors, back: returnAt };
    else delete attArmy.away[marchRef.id];
    tx.set(refs.attArmy, armyDoc(attArmy, now));

    // المدافع: يخسر قتلاه، ونصفهم يعود جرحى خلال 6 ساعات (11.6).
    const lost = {};
    for (const [id, s] of Object.entries(r.defender)) {
      if (s.lost > 0) {
        lost[id] = s.lost;
        defArmy.units[id] -= s.lost;
        if (defArmy.units[id] <= 0) delete defArmy.units[id];
      }
    }
    const wounded = scaled(lost, battle.defenderRecoveryPercent);
    const woundedAt = now + battle.defenderRecoveryHours * 3600000;
    if (Object.keys(wounded).length) defArmy.wounded.push({ units: wounded, at: woundedAt });
    if (defArmySnap.exists) tx.set(refs.defArmy, armyDoc(defArmy, now));

    // فوز المهاجم = غارة ناجحة: درع 4 ساعات، وبعد غارتين خلال 24 ساعة درع
    // حتى تكتمل 24 ساعة من أولاهما (11.5، 11.6).
    const defPatch = { ...defBase.patch };
    let shieldUntil = null;
    if (r.winner === "attacker") {
      const windowMs = battle.raidWindowHours * 3600000;
      const raids = [...(defRaw.raidLog || []).filter((t) => t > now - windowMs), now];
      shieldUntil = now + battle.postAttackShieldHours * 3600000;
      let reason = "postAttack";
      if (raids.length >= battle.maxSuccessfulRaidsPerDay) {
        shieldUntil = Math.max(shieldUntil, raids[0] + windowMs);
        reason = "raidCap";
      }
      Object.assign(defPatch, { raidLog: raids, shieldUntil, shieldReason: reason });
    }
    if (Object.keys(defPatch).length) tx.update(refs.defBase, defPatch);

    tx.update(marchRef, {
      status: anySurvived ? "returning" : "done",
      returnAt: anySurvived ? returnAt : null,
      outcome: r.winner === "attacker" ? "victory" : "defeat",
      survivors,
      reportId: reportRef.id,
    });

    const shared = {
      ...report,
      outcome: "battle",
      winner: r.winner,
      rounds: r.rounds,
      penalty: r.penalty,
      attacker: { ...report.attacker, units: r.attacker },
      defender: { ...report.defender, level: defBase.hqLevel, units: r.defender, wounded, woundedAt, towers: r.towers },
      timeline: r.timeline,
      shieldUntil,
    };
    tx.set(reportRef, { ...shared, side: "attacker" });
    tx.set(db.collection("users").doc(m.targetUid).collection("battleReports").doc(reportRef.id), {
      ...shared,
      side: "defender",
    });
    return anySurvived ? returnAt : null;
  });
}

/** يُنهي مسيرة عادت: تصير `done`، ويُثبَّت الجيش (الناجون في الوحدات الجاهزة). */
async function finishReturn(db, marchRef) {
  return db.runTransaction(async (tx) => {
    const marchSnap = await tx.get(marchRef);
    const m = marchSnap.data();
    const now = Date.now();
    if (!m || m.status !== "returning" || now < m.returnAt) return false;
    const armyRef = db.collection("armies").doc(m.ownerId);
    const armySnap = await tx.get(armyRef);
    tx.set(armyRef, armyDoc(settleArmy(armySnap.data() || {}, now), now));
    tx.update(marchRef, { status: "done" });
    return true;
  });
}

/** ينفّذ خطوة المسيرة المستحقة الآن، إن وُجدت. آمنة للتكرار. */
async function advance(marchId) {
  const db = admin.firestore();
  const marchRef = db.collection("marches").doc(marchId);
  const snap = await marchRef.get();
  const m = snap.data();
  if (!m) return { status: "missing" };
  const now = Date.now();
  if (m.status === "outbound" && now >= m.arriveAt) {
    const config = await getGameCoreConfig();
    const returnAt = await resolveArrival(db, config, marchRef);
    if (returnAt) await scheduleAdvance(marchId, "return", returnAt);
  } else if (m.status === "returning" && now >= m.returnAt) {
    await finishReturn(db, marchRef);
  }
  const after = (await marchRef.get()).data();
  return { status: after.status, reportId: after.reportId || null, due: after.status === "outbound" ? after.arriveAt : after.returnAt };
}

// المهمة المجدولة: تُنفَّذ عند الوصول وعند العودة. إن وصلت مبكراً تُعاد المحاولة.
exports.marchTask = onTaskDispatched(
  {
    region: REGION,
    retryConfig: { maxAttempts: 8, minBackoffSeconds: 5, maxBackoffSeconds: 60 },
    rateLimits: { maxConcurrentDispatches: 100 },
  },
  async (req) => {
    const { marchId, phase } = req.data || {};
    if (typeof marchId !== "string") return;
    const r = await advance(marchId);
    const pending = (phase === "arrive" && r.status === "outbound") || (phase === "return" && r.status === "returning");
    if (pending) throw new Error(`خطوة المسيرة ${marchId} (${phase}) لم تكتمل بعد`);
  }
);

// ── advanceMarch ─────────────────────────────────────────────────
// احتياط من العميل: يستدعيه أحد طرفي المسيرة عند انتهاء العدّاد.
exports.advanceMarch = gameCall(async (data, context) => {
  if (!context.auth) throw new HttpsError("unauthenticated", "يجب تسجيل الدخول");
  const marchId = data?.marchId;
  if (typeof marchId !== "string" || !marchId) throw new HttpsError("invalid-argument", "marchId مطلوب");
  const snap = await admin.firestore().collection("marches").doc(marchId).get();
  const m = snap.data();
  if (!m || (m.ownerId !== context.auth.uid && m.targetUid !== context.auth.uid)) {
    throw new HttpsError("not-found", "المسيرة غير موجودة");
  }
  return advance(marchId);
});
