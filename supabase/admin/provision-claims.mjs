import { applicationDefault, initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { provisionClaims } from "./claims.mjs";

// Run locally, with GOOGLE_APPLICATION_CREDENTIALS pointing outside the repo.
// This grants only the Supabase database role, never a school teacher/admin role.
const args = process.argv.slice(2);
if (
  args[0] !== "--project" || args[1] !== "reading-1eb24" ||
  args[2] !== "--uid" || args.length < 4
) {
  console.error(
    "Usage: node supabase/admin/provision-claims.mjs --project reading-1eb24 --uid UID [UID ...]",
  );
  process.exitCode = 1;
} else {
  try {
    const app = initializeApp({
      credential: applicationDefault(),
      projectId: args[1],
    });
    console.log(await provisionClaims(getAuth(app), args.slice(3)));
  } catch {
    console.error(
      "Claim setup failed. Check local credentials, UIDs, existing claims and project access. No credentials are printed.",
    );
    process.exitCode = 1;
  }
}
