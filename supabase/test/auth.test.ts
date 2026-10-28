import { test } from "node:test";
import assert from "node:assert/strict";
import { generateKeyPair, SignJWT } from "jose";
import { verifyFirebaseToken } from "../functions/recording-gateway/auth.ts";

test("validates the signature, exact Firebase project and required claim", async () => {
  const { privateKey, publicKey } = await generateKeyPair("RS256");
  const sign = (changes: Record<string, unknown> = {}) =>
    new SignJWT({
      role: "authenticated",
      auth_time: 100,
      iss: "https://securetoken.google.com/reading-1eb24",
      aud: "reading-1eb24",
      sub: "student",
      iat: Math.floor(Date.now() / 1000),
      exp: Math.floor(Date.now() / 1000) + 300,
      ...changes,
    })
      .setProtectedHeader({ alg: "RS256", kid: "test" }).sign(privateKey);
  assert.equal(
    (await verifyFirebaseToken(await sign(), "reading-1eb24", publicKey)).uid,
    "student",
  );
  for (
    const changes of [
      { role: "teacher" },
      { role: null },
      { iat: 9999999999 },
      { auth_time: 9999999999 },
    ]
  ) {
    await assert.rejects(
      verifyFirebaseToken(await sign(changes), "reading-1eb24", publicKey),
    );
  }
  await assert.rejects(
    verifyFirebaseToken(await sign(), "another-project", publicKey),
  );
  const other = await generateKeyPair("RS256");
  await assert.rejects(
    verifyFirebaseToken(await sign(), "reading-1eb24", other.publicKey),
  );
});
