const test = require("node:test");
const assert = require("node:assert");
const { afterMemberRemoved } = require("../clans");

test("عضو عادي يطلع: القائد يبقى", () => {
  const r = afterMemberRemoved({ leaderId: "a", memberIds: ["a", "b", "c"] }, "b");
  assert.deepStrictEqual(r, { remove: false, update: { memberIds: ["a", "c"] } });
});

test("القائد يطلع: القيادة لأقدم عضو", () => {
  const r = afterMemberRemoved({ leaderId: "a", memberIds: ["a", "b", "c"] }, "a");
  assert.deepStrictEqual(r, { remove: false, update: { memberIds: ["b", "c"], leaderId: "b" } });
});

test("قائد مفقود من القائمة: أقدم عضو يصير قائد", () => {
  const r = afterMemberRemoved({ leaderId: "gone", memberIds: ["b", "c"] }, "c");
  assert.deepStrictEqual(r, { remove: false, update: { memberIds: ["b"], leaderId: "b" } });
});

test("آخر عضو يطلع: العشيرة تنحذف", () => {
  assert.deepStrictEqual(afterMemberRemoved({ leaderId: "a", memberIds: ["a"] }, "a"), { remove: true });
});

test("مو عضو: ولا شي", () => {
  assert.strictEqual(afterMemberRemoved({ leaderId: "a", memberIds: ["a"] }, "z"), null);
});
