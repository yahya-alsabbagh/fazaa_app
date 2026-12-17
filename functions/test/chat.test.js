const test = require("node:test");
const assert = require("node:assert");
const { membershipPatch } = require("../chat");

test("نسخ أعضاء العشيرة: الخارج ينمسح والداخل ينضاف", () => {
  assert.deepStrictEqual(membershipPatch("c1", ["a", "b"], ["b", "c"]), {
    "clanMembers/c1/a": null,
    "userClan/a": null,
    "clanMembers/c1/b": true,
    "userClan/b": "c1",
    "clanMembers/c1/c": true,
    "userClan/c": "c1",
  });
});

test("حذف العشيرة يمسح كل أعضائها", () => {
  assert.deepStrictEqual(membershipPatch("c1", ["a"], []), { "clanMembers/c1/a": null, "userClan/a": null });
});
