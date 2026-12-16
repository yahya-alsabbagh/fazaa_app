// قواعد مشتركة للمباني والجيش (المواصفات 4.2، 8.3) — دوال صرفة بلا أي
// استدعاء شبكة، تُستخدم داخل المعاملات بـbase.js وbuildings.js وarmy.js.
//
// ⚠️ هذا الملف لا يُدمج بصادرات index.js (ليس فيه دوال قابلة للنشر)، لذا
// يجوز تصدير أي شيء منه بأمان.
//
// نظيره بالعميل: lib/core/models/game_rules.dart — أي تعديل بالمعادلات هنا
// يُطبَّق هناك أيضاً، وإلا عرض العميل أرقاماً يرفضها السيرفر.

const functions = require("firebase-functions");
const admin = require("firebase-admin");

async function getGameCoreConfig() {
  const snap = await admin.firestore().collection("config").doc("game_core_config").get();
  if (!snap.exists) {
    throw new functions.https.HttpsError("failed-precondition", "game_core_config غير موجود");
  }
  return snap.data();
}

/** يرجع مفتاحاً إلزامياً من الإعدادات، أو يرفض الطلب إن كان ناقصاً (لا قيم افتراضية بالكود). */
function requireConfig(value, key) {
  if (value === undefined || value === null) {
    throw new functions.https.HttpsError("failed-precondition", `${key} غير موجود بإعدادات اللعبة`);
  }
  return value;
}

// ── معادلات النمو (المواصفات 4.2) ────────────────────────────────
// القيمة عند خطوة n = الأساس × معامل النمو^n ، مقرّبة لأقرب عدد صحيح.
function scaleCost(baseCost, growth, steps) {
  const cost = {};
  for (const [resource, amount] of Object.entries(baseCost || {})) {
    cost[resource] = Math.round(amount * Math.pow(growth, steps));
  }
  return cost;
}

function scaleMinutes(baseMinutes, growth, steps) {
  return baseMinutes * Math.pow(growth, steps);
}

// ── مركز القيادة ─────────────────────────────────────────────────
// المعادلة من `hqUpgrade` (baseCost = كلفة الوصول للمستوى 2). أي مستوى له
// قيمة صريحة بـ`hqUpgradeCost.level<n>` / `hqUpgradeTimeMinutes.level<n>`
// يأخذها بدل المعادلة — للضبط اليدوي من لوحة التحكم.
function hqUpgradeSpec(config, targetLevel) {
  const formula = requireConfig(config.hqUpgrade, "hqUpgrade");
  if (targetLevel < 2 || targetLevel > formula.maxLevel) return null;
  const steps = targetLevel - 2;
  const cost = config.hqUpgradeCost?.[`level${targetLevel}`] ??
    scaleCost(formula.baseCost, formula.costGrowth, steps);
  const minutes = config.hqUpgradeTimeMinutes?.[`level${targetLevel}`] ??
    scaleMinutes(formula.baseTimeMinutes, formula.timeGrowth, steps);
  return { cost, minutes };
}

// ── المباني العامة ───────────────────────────────────────────────
// المستوى 1 = البناء نفسه بالكلفة الأساسية، وكل مستوى بعده ينمو بالمعادلة.
function buildingGrowth(config, def) {
  const global = requireConfig(config.buildingGrowth, "buildingGrowth");
  return {
    costGrowth: def.costGrowth ?? global.costGrowth,
    timeGrowth: def.timeGrowth ?? global.timeGrowth,
    maxLevel: Math.min(def.maxLevel ?? global.maxLevel, global.maxLevel),
  };
}

// الوقت من جدول المستويات لو موجود (`timeTableMinutes.level<n>` بالمبنى نفسه،
// وإلا بـ`buildingGrowth`)، وإلا من المعادلة. الجدول العام هو أوقات المباني
// العادية، والمبنى يكدر يحط جدوله الخاص.
// الكلفة بنفس الطريقة: `costMultiplierTable.level<n>` = مضاعف كلفة المستوى 1،
// وإلا معادلة `costGrowth`.
function buildingUpgradeSpec(config, def, targetLevel) {
  const growth = buildingGrowth(config, def);
  const steps = targetLevel - 1;
  const key = `level${targetLevel}`;
  const tableMinutes = def.timeTableMinutes?.[key] ?? config.buildingGrowth?.timeTableMinutes?.[key];
  const costMultiplier = def.costMultiplierTable?.[key] ?? config.buildingGrowth?.costMultiplierTable?.[key];
  return {
    cost: costMultiplier !== undefined
      ? scaleCost(def.baseCost, costMultiplier, 1)
      : scaleCost(def.baseCost, growth.costGrowth, steps),
    minutes: tableMinutes ?? scaleMinutes(def.baseTimeMinutes, growth.timeGrowth, steps),
    maxLevel: growth.maxLevel,
  };
}

// ── مباني الإنتاج (المواصفات 3.3، 4.3) ──────────────────────────
// `buildings.<id>.production` = {output, baseRatePerHour, rateGrowth,
// capacityHours, inputs: {مورد: كمية لكل وحدة ناتجة}}. الإنتاج كسول: يتجمع
// من `productionAt.<id>` بقاعدة اللاعب، لحد `capacityHours` ساعة، ويتحوّل
// لمورد لما يجمعه اللاعب (collectProduction) حسب المدخلات الموجودة عنده.
function productionSpec(def, level) {
  const p = def.production;
  if (!p || level < 1) return null;
  return {
    output: requireConfig(p.output, `production.output`),
    ratePerHour: requireConfig(p.baseRatePerHour, "production.baseRatePerHour") *
      Math.pow(requireConfig(p.rateGrowth, "production.rateGrowth"), level - 1),
    capacityHours: requireConfig(p.capacityHours, "production.capacityHours"),
    inputs: p.inputs || {},
  };
}

/** المتجمّع الآن (عدد صحيح) وبداية الفترة المحسوبة (بعد قص السعة). */
function accruedProduction(spec, productionAt, now) {
  if (!spec || !productionAt || now <= productionAt) return { amount: 0, from: productionAt || now };
  const from = Math.max(productionAt, now - spec.capacityHours * 3600000);
  return { amount: Math.floor(((now - from) / 3600000) * spec.ratePerHour), from };
}

// ── الاكتمال الكسول للقاعدة ──────────────────────────────────────
// بلا cron: أي ترقية انتهى وقتها تُعتبر مكتملة، وتُثبَّت بقاعدة البيانات عند
// أول عملية كتابة لاحقة على القاعدة. يرجع الحالة الفعلية + الحقول اللي
// تثبّتها (`patch`) لتُدمج بنفس tx.update.
function settleBase(base, now) {
  const patch = {};
  let hqLevel = base.hqLevel || 1;
  let hqUpgrade = base.hqUpgrade || null;
  if (hqUpgrade && now >= hqUpgrade.completeAt) {
    hqLevel = hqUpgrade.targetLevel;
    hqUpgrade = null;
    patch.hqLevel = hqLevel;
    patch.hqUpgrade = admin.firestore.FieldValue.delete();
  }

  const buildings = {};
  for (const [id, b] of Object.entries(base.buildings || {})) buildings[id] = { ...b };
  const upgrades = {};
  for (const [id, u] of Object.entries(base.buildingUpgrades || {})) {
    if (now >= u.completeAt) {
      buildings[id] = { ...(buildings[id] || {}), level: u.targetLevel };
      patch[`buildings.${id}.level`] = u.targetLevel;
      patch[`buildingUpgrades.${id}`] = admin.firestore.FieldValue.delete();
    } else {
      upgrades[id] = u;
    }
  }

  // الأبراج (المواصفات 5): `towers.<slot>` = {type, completeAt}. البرج قيد
  // البناء حتى completeAt، ويشغل عاملاً حتى ذلك الحين.
  const towers = {};
  let towersBuilding = 0;
  for (const [slot, t] of Object.entries(base.towers || {})) {
    towers[slot] = { ...t };
    if (now < (t.completeAt || 0)) towersBuilding++;
  }

  // تقنية الأبراج (المواصفات 6.2): مستوى لكل نوع، وتطوير واحد في الوقت نفسه.
  const towerTech = { ...(base.towerTech || {}) };
  let towerTechUpgrade = base.towerTechUpgrade || null;
  if (towerTechUpgrade && now >= towerTechUpgrade.completeAt) {
    towerTech[towerTechUpgrade.towerId] = towerTechUpgrade.targetLevel;
    patch[`towerTech.${towerTechUpgrade.towerId}`] = towerTechUpgrade.targetLevel;
    patch.towerTechUpgrade = admin.firestore.FieldValue.delete();
    towerTechUpgrade = null;
  }

  const activeConstructions = Object.keys(upgrades).length + (hqUpgrade ? 1 : 0) + towersBuilding;
  return {
    hqLevel, hqUpgrade, buildings, upgrades, towers, towerTech, towerTechUpgrade, activeConstructions, patch,
  };
}

// ── عمّال البناء (المواصفات 17.1) ────────────────────────────────
// `buildQueueSlots` = العمّال الدائمين للكل. العامل الثاني فعّال لو مشترى
// دائماً (`builders.secondPermanent`) أو ضمن مدة تجربة/إيجار (`builders.secondUntil`).
function secondBuilderActive(userData, now) {
  const b = userData.builders || {};
  return b.secondPermanent === true || (b.secondUntil || 0) > now;
}

/**
 * يحجز عاملاً لعملية بناء جديدة. لو كل العمّال مشغولين والتجربة المجانية ما
 * انستخدمت، يفعّلها تلقائياً (القرار: التجربة تبدي أول ما يحتاج اللاعب عاملاً
 * ثانياً). يرجع حقول وثيقة اللاعب اللي لازم تنكتب، أو يرفض الطلب.
 */
function reserveBuilder(config, userData, activeConstructions, now) {
  const permanentSlots = requireConfig(config.buildQueueSlots, "buildQueueSlots");
  const second = requireConfig(config.secondBuilder, "secondBuilder");
  const active = secondBuilderActive(userData, now);
  const slots = permanentSlots + (active ? 1 : 0);
  if (activeConstructions < slots) return { userPatch: {}, trialActivated: false };

  const b = userData.builders || {};
  if (!active && !b.secondTrialStartedAt && activeConstructions < permanentSlots + 1) {
    return {
      userPatch: {
        "builders.secondTrialStartedAt": now,
        "builders.secondUntil": now + second.trialHours * 3600000,
      },
      trialActivated: true,
    };
  }
  throw new functions.https.HttpsError(
    "failed-precondition",
    active
      ? "كل العمّال مشغولين. انتظر لما يخلص بناء"
      : `العامل مشغول. تكدر تستأجر العامل الثاني بـ${second.rentGemPrice} جوهرة لمدة ${Math.round(second.rentHours / 24)} أيام`
  );
}

// ── الجيش (المواصفات 8.3) ────────────────────────────────────────
function armyCapacity(config, hqLevel) {
  const cap = requireConfig(config.armyCapacity, "armyCapacity");
  return cap.base + cap.perLevelSquared * hqLevel * hqLevel;
}

// التدريب كسول أيضاً: كل دفعة {unitId, count, startAt, secondsPerUnit}
// تُخرج وحدة كل secondsPerUnit. الدفعات داخل طابور المبنى الواحد متتالية.
function settleArmy(army, now) {
  const units = { ...(army.units || {}) };
  const queues = {};
  for (const [buildingId, queue] of Object.entries(army.queues || {})) {
    const remaining = [];
    for (const batch of queue) {
      const unitMs = batch.secondsPerUnit * 1000;
      const done = now > batch.startAt
        ? Math.min(batch.count, Math.floor((now - batch.startAt) / unitMs))
        : 0;
      if (done > 0) units[batch.unitId] = (units[batch.unitId] || 0) + done;
      if (done < batch.count) {
        remaining.push({ ...batch, count: batch.count - done, startAt: batch.startAt + done * unitMs });
      }
    }
    if (remaining.length) queues[buildingId] = remaining;
  }

  // الجيوش الخارجة (المواصفات 8.4): `away.<marchId>` = {units, back}. الوحدات
  // خارج القاعدة حتى تعود (`back`)، ثم تنضم للجاهزة. `back` غائب ما دام
  // الجيش في طريقه للهدف.
  const away = {};
  for (const [marchId, a] of Object.entries(army.away || {})) {
    if (a.back && now >= a.back) addUnits(units, a.units);
    else away[marchId] = a;
  }
  // جرحى المستوصف (المواصفات 11.6): `wounded` = [{units, at}] يعودون عند `at`.
  const wounded = [];
  for (const w of army.wounded || []) {
    if (now >= w.at) addUnits(units, w.units);
    else wounded.push(w);
  }
  return { units, queues, away, wounded };
}

function addUnits(target, add) {
  for (const [id, n] of Object.entries(add || {})) {
    if (n > 0) target[id] = (target[id] || 0) + n;
  }
}

/** الحقول التي تُكتب لوثيقة الجيش بعد التسوية، كاملة (تُستعمل مع tx.set). */
function armyDoc(army, now) {
  return { units: army.units, queues: army.queues, away: army.away, wounded: army.wounded, updatedAt: now };
}

/** أقصى عدد جيوش خارجة في الوقت نفسه (المواصفات 8.4). */
function maxArmies(config, hqLevel) {
  const m = requireConfig(config.battle?.maxArmies, "battle.maxArmies");
  return Math.min(m.cap, m.base + Math.floor(hqLevel / m.perLevels));
}

// ── الدروع (المواصفات 11.5، 11.6) ────────────────────────────────
// درع اللاعب الجديد: من تثبيت القاعدة لمدة `newPlayerShieldDays` يوماً، أو حتى
// يصل مركز القيادة إلى `newPlayerShieldMaxHq` (أيهما أسبق)، ويسقط نهائياً إن
// هاجم اللاعب (`newbieShieldBroken`). درع ما بعد الهجوم ودرع سقف الغارات
// اليومي يُحفظان في `shieldUntil` بوثيقة القاعدة، ويسقطان أيضاً إن هاجم.
function shieldState(config, base, hqLevel, now) {
  const b = requireConfig(config.battle, "battle");
  const createdAt = base.createdAt?.toMillis ? base.createdAt.toMillis() : Number(base.createdAt) || 0;
  if (!base.newbieShieldBroken && createdAt && hqLevel < b.newPlayerShieldMaxHq) {
    const until = createdAt + b.newPlayerShieldDays * 86400000;
    if (now < until) return { active: true, until, reason: "newPlayer" };
  }
  if ((base.shieldUntil || 0) > now) {
    return { active: true, until: base.shieldUntil, reason: base.shieldReason || "postAttack" };
  }
  return { active: false, until: 0, reason: null };
}

/** سعة الدفعة الواحدة لمبنى تدريب بمستواه (`trainingCapacityTable.level<n>`). */
function trainingCapacity(buildingDef, level, buildingId) {
  const table = requireConfig(buildingDef.trainingCapacityTable, `buildings.${buildingId}.trainingCapacityTable`);
  return requireConfig(table[`level${level}`], `buildings.${buildingId}.trainingCapacityTable.level${level}`);
}

function queueEndsAt(queue) {
  let end = 0;
  for (const b of queue || []) end = Math.max(end, b.startAt + b.count * b.secondsPerUnit * 1000);
  return end;
}

/** مساحة التخزين المحجوزة: الوحدات الجاهزة + كل ما بالطوابير. */
function armyUsedStorage(config, settled) {
  const unitDefs = config.units || {};
  const storageOf = (unitId) => requireConfig(unitDefs[unitId]?.storage, `units.${unitId}.storage`);
  let used = 0;
  for (const [unitId, count] of Object.entries(settled.units)) used += count * storageOf(unitId);
  for (const queue of Object.values(settled.queues)) {
    for (const b of queue) used += b.count * storageOf(b.unitId);
  }
  return used;
}

// ── الموارد ───────────────────────────────────────────────────────
// الذهب حقل مستقل بوثيقة اللاعب (`gold`)، وباقي الموارد تحت `resources`.
function balanceOf(userData, resource) {
  return resource === "gold" ? (userData.gold || 0) : (userData.resources?.[resource] || 0);
}

function resourceName(config, resource) {
  return config.resourceDisplayName?.[resource] || resource;
}

/** يرفض الطلب إن ما كفت الموارد، ويذكر الناقص بالاسم المعروض. */
function assertAffordable(config, userData, cost) {
  const missing = Object.entries(cost)
    .filter(([resource, amount]) => balanceOf(userData, resource) < amount)
    .map(([resource, amount]) => `${amount - balanceOf(userData, resource)} ${resourceName(config, resource)}`);
  if (missing.length) {
    throw new functions.https.HttpsError("failed-precondition", `الموارد ما تكفي. ينقصك: ${missing.join("، ")}`);
  }
}

function deductionPatch(cost) {
  const patch = {};
  for (const [resource, amount] of Object.entries(cost)) {
    if (!amount) continue;
    const field = resource === "gold" ? "gold" : `resources.${resource}`;
    patch[field] = admin.firestore.FieldValue.increment(-amount);
  }
  return patch;
}

module.exports = {
  getGameCoreConfig,
  secondBuilderActive,
  reserveBuilder,
  requireConfig,
  hqUpgradeSpec,
  buildingUpgradeSpec,
  productionSpec,
  accruedProduction,
  balanceOf,
  resourceName,
  settleBase,
  armyCapacity,
  settleArmy,
  armyDoc,
  addUnits,
  maxArmies,
  shieldState,
  queueEndsAt,
  trainingCapacity,
  armyUsedStorage,
  assertAffordable,
  deductionPatch,
};
