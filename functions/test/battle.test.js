// اختبارات محرك المعركة. التشغيل: node --test functions/test
const test = require("node:test");
const assert = require("node:assert");
const { simulateBattle, levelGapPenalty, towerStats, combatPower } = require("../battle");

const config = {
  units: {
    rifleman: { attack: 10, defense: 5, health: 40, frontMass: 1, exposure: 3, order: 1, tags: ["infantry"] },
    rpg: { attack: 45, defense: 8, health: 70, frontMass: 3, exposure: 2, order: 2, tags: ["infantry"], bonusVs: { tower: 3, armored: 3 } },
    sniper: { attack: 90, defense: 2, health: 45, frontMass: 5, exposure: 1, order: 3, tags: ["infantry"], bonusVs: { tower: 1.5 } },
  },
  towers: {
    gatling: { stats: { dps: 60, defense: 15, health: 300 }, bonusVs: { infantry: 1.5 } },
    inferno: { stats: { dps: 20, defense: 18, health: 280 }, aoeTargets: 8 },
  },
  towerTech: { growth: { attack: 1.15, health: 1.2, defense: 1.1 } },
  battle: {
    frontWidth: 1000, maxRounds: 30, aoeCap: 50, towerSecondsPerRound: 2.5, towerHealthMultiplier: 9,
    levelGapPenaltyPerLevel: 0.03, levelGapPenaltyMax: 0.9,
  },
};
const towers = (types, tech = 1) => types.map((type, i) => ({ slot: String(i), type, tech }));
const fight = (a, d, t = [], la = 8, ld = 8) =>
  simulateBattle({ attackerUnits: a, defenderUnits: d, towers: t, attackerLevel: la, defenderLevel: ld, config });

test("النتيجة حتمية: المدخلات نفسها تعطي النتيجة نفسها", () => {
  const a = fight({ rifleman: 400, rpg: 50 }, { rifleman: 300 }, towers(["gatling", "inferno"]));
  const b = fight({ rifleman: 400, rpg: 50 }, { rifleman: 300 }, towers(["gatling", "inferno"]));
  assert.deepStrictEqual(a, b);
});

test("عقوبة فارق المستوى (8.6): 3% لكل مستوى، وسقفها 90%، ولا بونص للأضعف", () => {
  assert.strictEqual(levelGapPenalty(config.battle, 18, 8), 0.3);
  assert.strictEqual(levelGapPenalty(config.battle, 80, 8), 0.9);
  assert.strictEqual(levelGapPenalty(config.battle, 5, 10), 0);
});

test("الأبراج تعطي المدافع أفضلية: جيش مساوٍ يخسر، وجيش أكبر بالثلث يفوز", () => {
  assert.strictEqual(fight({ rifleman: 300 }, { rifleman: 300 }, towers(["gatling", "gatling"])).winner, "defender");
  const win = fight({ rifleman: 400 }, { rifleman: 300 }, towers(["gatling", "gatling"]));
  assert.strictEqual(win.winner, "attacker");
  assert.ok(win.towers.every((t) => t.fell));
});

test("المهاجم لا يصيب الأبراج قبل سقوط وحدات المدافع", () => {
  const r = fight({ rifleman: 300 }, { rifleman: 300 }, towers(["gatling", "gatling"]));
  assert.ok(r.towers.every((t) => !t.fell));
});

test("قاعدة بلا جيش وبرجين تصمد أمام هجوم صغير", () => {
  assert.strictEqual(fight({ rifleman: 50 }, {}, towers(["gatling", "gatling"])).winner, "defender");
  assert.strictEqual(fight({ rifleman: 300 }, {}, towers(["gatling", "gatling"])).winner, "attacker");
});

test("تقنية البرج ترفع قوته (6.2)", () => {
  const t1 = towerStats(config.towers.gatling, 1, config.towerTech.growth, config.battle);
  const t5 = towerStats(config.towers.gatling, 5, config.towerTech.growth, config.battle);
  assert.ok(Math.abs(t5.attack / t1.attack - Math.pow(1.15, 4)) < 1e-9);
  assert.ok(Math.abs(t5.health / t1.health - Math.pow(1.2, 4)) < 1e-9);
});

test("الحارس يمتص النيران فيحمي الرامي خلفه", () => {
  const r = fight({ rifleman: 300, sniper: 100 }, { rifleman: 600 });
  assert.strictEqual(r.winner, "attacker");
  const lossRate = (s) => s.lost / s.sent;
  assert.ok(lossRate(r.attacker.rifleman) > lossRate(r.attacker.sniper));
});

test("عرض الجبهة: الاحتياط يدخل كلما سقط من في الأمام", () => {
  const r = fight({ rifleman: 3000 }, { rifleman: 1200 });
  assert.strictEqual(r.winner, "attacker");
  assert.ok(r.rounds > 1);
  assert.strictEqual(r.defender.rifleman.lost, 1200);
});

test("الخسائر لا تتجاوز المرسَل، والمجموع متسق", () => {
  const r = fight({ rifleman: 500, rpg: 80, sniper: 40 }, { rifleman: 400, rpg: 60 }, towers(["gatling", "inferno"], 3));
  for (const side of [r.attacker, r.defender]) {
    for (const s of Object.values(side)) {
      assert.ok(s.lost >= 0 && s.survived >= 0 && s.lost + s.survived === s.sent);
    }
  }
});

test("القوة القتالية الموحّدة (8.2)", () => {
  assert.strictEqual(combatPower({ rifleman: 100 }, config.units), 600);
});
