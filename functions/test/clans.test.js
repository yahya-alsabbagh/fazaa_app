const test = require("node:test");
const assert = require("node:assert");
const { afterMemberRemoved } = require("../clans");

test("عضو عادي يطلع: القائد يبقى", () => {
  const r = afterMemberRemoved({ leaderId: "a", memberIds: ["a", "b", "c"] }, "b");
  assert.deepStrictEqual(r, { remove: false, update: { memberIds: ["a", "c"] } });
});

test("القائد يطلع وعنده نواب: القيادة لأول نائب", () => {
  const r = afterMemberRemoved({ leaderId: "a", memberIds: ["a", "b", "c", "d"], deputyIds: ["c", "d"] }, "a");
  assert.deepStrictEqual(r, { remove: false, update: { memberIds: ["b", "c", "d"], leaderId: "c", deputyIds: ["d"] } });
});

test("القائد يطلع بلا نواب: القيادة لأقدم عضو", () => {
  const r = afterMemberRemoved({ leaderId: "a", memberIds: ["a", "b", "c"] }, "a");
  assert.deepStrictEqual(r, { remove: false, update: { memberIds: ["b", "c"], leaderId: "b" } });
});

test("نائب يطلع: يُشال من النواب", () => {
  const r = afterMemberRemoved({ leaderId: "a", memberIds: ["a", "b", "c"], deputyIds: ["b"] }, "b");
  assert.deepStrictEqual(r, { remove: false, update: { memberIds: ["a", "c"], deputyIds: [] } });
});

test("نائب محذوف سابقاً لا يرث القيادة", () => {
  const r = afterMemberRemoved({ leaderId: "a", memberIds: ["a", "b", "c"], deputyIds: ["gone", "c"] }, "a");
  assert.deepStrictEqual(r, { remove: false, update: { memberIds: ["b", "c"], leaderId: "c", deputyIds: [] } });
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
