// Accepts the Firebase Admin Auth interface. Never takes claims from a client.
export async function provisionClaims(auth, uids) {
  if (
    !Array.isArray(uids) || !uids.length || uids.length > 100 ||
    uids.some((uid) =>
      typeof uid !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(uid)
    )
  ) {
    throw Error("Supply 1–100 explicit Firebase user UIDs.");
  }
  const users = [];
  // Validate the entire requested batch before making the first change.
  for (const uid of new Set(uids)) {
    const user = await auth.getUser(uid);
    if (user.disabled) throw Error("disabled-user");
    const claims = user.customClaims ?? {};
    if (claims.role != null && claims.role !== "authenticated") {
      throw Error("conflicting-role");
    }
    users.push({ uid, claims });
  }
  let updated = 0, ready = 0;
  for (const { uid, claims } of users) {
    if (claims.role === "authenticated") {
      ready++;
      continue;
    }
    await auth.setCustomUserClaims(uid, { ...claims, role: "authenticated" });
    updated++;
  }
  return { updated, ready };
}
