import { test } from "node:test";
import assert from "node:assert/strict";
import { provisionClaims } from "../admin/claims.mjs";

test("claim provisioning preserves existing claims, skips ready users and rejects conflicting roles", async () => {
  const users = new Map([
    ["one", { customClaims: { school: "pilot" }, disabled: false }],
    ["two", { customClaims: { role: "authenticated" }, disabled: false }],
    ["three", { customClaims: { role: "admin" }, disabled: false }],
    ["four", { customClaims: {}, disabled: true }],
  ]);
  const auth = {
    getUser: async (uid: string) => users.get(uid)!,
    setCustomUserClaims: async (uid: string, claims: object) => {
      users.set(uid, { customClaims: claims, disabled: false });
    },
  };
  assert.deepEqual(await provisionClaims(auth, ["one", "two"]), {
    updated: 1,
    ready: 1,
  });
  assert.deepEqual(users.get("one")!.customClaims, {
    school: "pilot",
    role: "authenticated",
  });
  await assert.rejects(provisionClaims(auth, ["three"]), /conflicting-role/);
  await assert.rejects(provisionClaims(auth, ["four"]), /disabled-user/);
  assert.deepEqual(users.get("three")!.customClaims, { role: "admin" });
});
