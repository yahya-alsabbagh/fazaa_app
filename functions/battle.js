// محرك المعركة (المواصفات 8 و11): دالة صرفة بلا أي استدعاء شبكة أو عشوائية،
// فالمدخلات نفسها تعطي النتيجة نفسها دائماً. تستعملها marches.js عند وصول
// الجيش، وتُختبر وحدها في functions/test/battle.test.js.
//
// المعركة جولات. في كل جولة يضرب الطرفان معاً:
// - الخط الأمامي لكل طرف يتسع لـ`battle.frontWidth` من كتلة الجبهة (11.2)،
//   والوحدات الزائدة تنتظر في الاحتياط وتدخل كلما سقط من في الأمام.
// - الأبراج على السور خارج عرض الجبهة، وتطلق من الجولة الأولى. المهاجم لا
//   يصيبها إلا بعد أن تسقط كل وحدات المدافع.
// - الضرر = الهجوم × مضاعف النوع × 100 ÷ (100 + دفاع الهدف) (8.1)، ويتوزع
//   على أهداف الخط الأمامي بنسبة تعرّضها (`exposure`، وإلا كتلة الجبهة)، فالحارس
//   يمتص أكثر النيران والرامي يختبئ خلفه. الضرر المحيطي يصيب حتى
//   `battle.aoeCap` وحدة (11.3).
// - عقوبة فارق المستوى تخفّض ضرر المهاجم الأعلى مستوى (8.6).
// يفوز المهاجم إن سقطت كل وحدات المدافع وكل أبراجه قبل `battle.maxRounds`،
// وإلا فاز المدافع.

const EPS = 1e-9;

/** نسبة تخفيض قوة المهاجم (8.6). لا بونص للمهاجم الأقل مستوى. */
function levelGapPenalty(battle, attackerLevel, defenderLevel) {
  const gap = attackerLevel - defenderLevel;
  if (gap <= 0) return 0;
  return Math.min(battle.levelGapPenaltyMax, battle.levelGapPenaltyPerLevel * gap);
}

/** إحصاءات البرج عند مستوى تقنية نوعه (6.2)، محوّلة لجولة واحدة. */
function towerStats(def, tech, growth, battle) {
  const s = def.stats || {};
  const n = Math.max(1, tech || 1) - 1;
  return {
    attack: (s.dps || 0) * battle.towerSecondsPerRound * Math.pow(growth.attack, n),
    defense: (s.defense || 0) * Math.pow(growth.defense, n),
    health: (s.health || 0) * battle.towerHealthMultiplier * Math.pow(growth.health, n),
  };
}

function unitStack(id, count, def) {
  return {
    kind: "unit",
    id,
    sent: count,
    count,
    attack: def.attack || 0,
    defense: def.defense || 0,
    health: def.health || 1,
    frontMass: def.frontMass || 1,
    exposure: def.exposure ?? def.frontMass ?? 1,
    order: def.order ?? 99,
    tags: def.tags || [],
    bonusVs: def.bonusVs || {},
    aoeTargets: def.aoeTargets || 0,
    ignoreDefense: def.ignoreDefensePercent || 0,
    hp: count * (def.health || 1),
  };
}

function towerStack(slot, type, tech, def, growth, battle) {
  const st = towerStats(def, tech, growth, battle);
  return {
    kind: "tower",
    id: type,
    slot,
    tech: tech || 1,
    sent: 1,
    count: 1,
    attack: st.attack,
    defense: st.defense,
    health: st.health,
    frontMass: 1,
    exposure: 1,
    tags: ["tower", ...(def.tags || [])],
    bonusVs: def.bonusVs || {},
    aoeTargets: def.aoeTargets || 0,
    ignoreDefense: def.ignoreDefensePercent || 0,
    hp: st.health,
  };
}

const alive = (s) => s.hp > EPS;
const liveCount = (s) => (alive(s) ? Math.ceil(s.hp / s.health - EPS) : 0);

/** وحدات الخط الأمامي لطرف: `{stack, count}` حتى يمتلئ عرض الجبهة. */
function frontLine(stacks, width) {
  const front = [];
  let mass = 0;
  for (const s of stacks) {
    const n = liveCount(s);
    if (n === 0) continue;
    const room = width - mass;
    if (room < s.frontMass && front.length > 0) break;
    const take = Math.max(1, Math.min(n, Math.floor(room / s.frontMass)));
    front.push({ stack: s, count: take });
    mass += take * s.frontMass;
    if (mass >= width) break;
  }
  return front;
}

function multiplierVs(source, target) {
  let m = 1;
  for (const tag of target.tags) {
    if (source.bonusVs[tag]) m *= source.bonusVs[tag];
  }
  return m;
}

/**
 * ضرر جولة واحدة من [shooters] على [targets] (كلاهما `{stack, count}`).
 * يرجع خريطة `stack → ضرر` دون تطبيقه، حتى يضرب الطرفان معاً.
 */
function roundDamage(shooters, targets, scale, aoeCap) {
  const out = new Map();
  if (!targets.length) return out;
  const exposure = targets.map((t) => t.count * t.stack.exposure);
  const totalExposure = exposure.reduce((a, b) => a + b, 0);
  const targetUnits = targets.reduce((a, t) => a + t.count, 0);
  for (const { stack: s, count } of shooters) {
    if (s.attack <= 0) continue;
    const hits = s.aoeTargets > 0 ? Math.min(s.aoeTargets, aoeCap, targetUnits) : 1;
    const raw = count * s.attack * hits * scale;
    targets.forEach((t, i) => {
      const share = exposure[i] / totalExposure;
      const def = t.stack.defense * (1 - s.ignoreDefense);
      const dmg = raw * share * multiplierVs(s, t.stack) * (100 / (100 + def));
      out.set(t.stack, (out.get(t.stack) || 0) + dmg);
    });
  }
  return out;
}

/**
 * يحاكي المعركة كاملة.
 * @param {object} p
 * @param {Object<string, number>} p.attackerUnits وحدات المهاجم
 * @param {Object<string, number>} p.defenderUnits وحدات المدافع في القاعدة
 * @param {Array<{slot: string, type: string, tech: number}>} p.towers أبراج المدافع المكتملة
 * @param {number} p.attackerLevel مستوى مركز قيادة المهاجم
 * @param {number} p.defenderLevel مستوى مركز قيادة المدافع
 * @param {object} p.config game_core_config (units، towers، towerTech.growth، battle)
 */
function simulateBattle(p) {
  const { config } = p;
  const battle = config.battle;
  const unitDefs = config.units || {};
  const growth = config.towerTech.growth;
  const order = (a, b) => a.order - b.order || (a.id < b.id ? -1 : 1);

  const attackers = Object.entries(p.attackerUnits)
    .filter(([, n]) => n > 0)
    .map(([id, n]) => unitStack(id, n, unitDefs[id] || {}))
    .sort(order);
  const defenders = Object.entries(p.defenderUnits || {})
    .filter(([, n]) => n > 0)
    .map(([id, n]) => unitStack(id, n, unitDefs[id] || {}))
    .sort(order);
  const towers = (p.towers || [])
    .filter((t) => config.towers?.[t.type])
    .map((t) => towerStack(t.slot, t.type, t.tech, config.towers[t.type], growth, battle));

  const penalty = levelGapPenalty(battle, p.attackerLevel, p.defenderLevel);
  const attackScale = 1 - penalty;

  let rounds = 0;
  const timeline = [];
  while (rounds < battle.maxRounds) {
    const aFront = frontLine(attackers, battle.frontWidth);
    const dFront = frontLine(defenders, battle.frontWidth);
    const liveTowers = towers.filter(alive).map((t) => ({ stack: t, count: 1 }));
    if (!aFront.length || (!dFront.length && !liveTowers.length)) break;
    rounds++;

    // المهاجم يصيب وحدات المدافع، ولا يصل السور إلا بعد سقوطها كلها.
    const aTargets = dFront.length ? dFront : liveTowers;
    const toDefender = roundDamage(aFront, aTargets, attackScale, battle.aoeCap);
    const toAttacker = roundDamage([...dFront, ...liveTowers], aFront, 1, battle.aoeCap);
    for (const [s, dmg] of [...toDefender, ...toAttacker]) s.hp = Math.max(0, s.hp - dmg);

    timeline.push({
      attacker: attackers.reduce((a, s) => a + liveCount(s), 0),
      defender: defenders.reduce((a, s) => a + liveCount(s), 0),
      towers: towers.filter(alive).length,
    });
  }

  const defenderBeaten = defenders.every((s) => !alive(s)) && towers.every((t) => !alive(t));
  const attackerAlive = attackers.some(alive);
  const summarize = (stacks) => {
    const out = {};
    for (const s of stacks) out[s.id] = { sent: s.sent, survived: liveCount(s), lost: s.sent - liveCount(s) };
    return out;
  };
  return {
    winner: defenderBeaten && attackerAlive ? "attacker" : "defender",
    rounds,
    penalty,
    attacker: summarize(attackers),
    defender: summarize(defenders),
    towers: towers.map((t) => ({ slot: t.slot, type: t.id, tech: t.tech, fell: !alive(t) })),
    timeline,
  };
}

/** القوة القتالية الموحّدة (8.2): (الهجوم + الدفاع) × الصحة ÷ 100 لكل وحدة. */
function combatPower(units, unitDefs) {
  let cp = 0;
  for (const [id, n] of Object.entries(units || {})) {
    const d = unitDefs[id];
    if (d) cp += n * ((d.attack || 0) + (d.defense || 0)) * (d.health || 0) / 100;
  }
  return Math.round(cp);
}

module.exports = { simulateBattle, levelGapPenalty, towerStats, combatPower };
