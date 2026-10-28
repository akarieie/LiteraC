import { createRemoteJWKSet, jwtVerify, type JWTVerifyGetKey } from "jose";

const googleKeys = createRemoteJWKSet(
  new URL(
    "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com",
  ),
);

export async function verifyFirebaseToken(
  token: string,
  project: string,
  keys: CryptoKey | JWTVerifyGetKey = googleKeys,
) {
  const { payload } = await jwtVerify(token, keys as JWTVerifyGetKey, {
    algorithms: ["RS256"],
    issuer: `https://securetoken.google.com/${project}`,
    audience: project,
    requiredClaims: ["exp", "iat", "auth_time", "sub"],
  });
  const now = Math.floor(Date.now() / 1000);
  if (
    !payload.sub || payload.sub.length > 128 ||
    payload.role !== "authenticated" ||
    typeof payload.iat !== "number" || payload.iat > now ||
    typeof payload.auth_time !== "number" || payload.auth_time > now
  ) throw new Error("invalid-token");
  return { uid: payload.sub };
}
