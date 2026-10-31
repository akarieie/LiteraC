# Private recording foundation

This document covers the original private recording foundation and its owner-operated secrets, claim, quota and retention setup. Read-aloud capture, take history, durable queue and teacher review are now implemented on the read-aloud branch. **For an existing deployment, follow [the additive read-aloud upgrade](READ_ALOUD.md); do not rerun the initial empty-bucket migration or reset counters.** Existing quiz-only assignments retain their behavior. Session history is not proof of independent reading.

## What this adds

- Connected app initialization with the public Supabase project URL/key in `config/reading-1eb24.json`. Firebase remains the only login. No audio call at startup and no administrator key in Flutter.
- Typed, account-scoped upload/status/download client, accessible from the Firebase repository through `RecordingProvider`. The durable read-aloud queue retains unsent bytes until a matching accepted receipt is saved.
- Firebase-token-authenticated `recording-gateway`, server-side Firestore profile/assignment checks, private Storage and a service-only quota/retention ledger. No Firestore rule/schema change or Firebase Functions deployment.
- The original foundation accepts one immutable final AAC-LC/M4A recording per assignment; the additive read-aloud migration extends this to immutable per-take files and an ordinal current-final pointer. Max 2,000,000 bytes and container duration 180,000 ms. Unfragmented audio-only MP4 is required. Validation checks required sample tables, chunk offsets, AAC-LC decoder configuration and frame counts as well as header/sample timelines. It does not decode every sample or establish who spoke. The native recorder stops at 179 seconds to leave room for AAC encoder padding below the hard duration ceiling.

## Deployment order (project owner)

Use the reviewed branch after merge, or its exact reviewed commit for testing. Keep Firebase on Spark and Supabase organization on Free. These commands change cloud state; they have not been run by the assistant. Do not enable Firebase Functions/Identity Platform or upgrade billing for this feature.

### 1. Database and function

From the repository root, with Node 22+ and the Supabase CLI available through npm:

```bash
npm --prefix supabase ci
npx supabase login
npx supabase link --project-ref ynmcptplhzfvcwtgabrl
npx supabase db push
```

For a new empty installation only, review the foundation migration before applying. It requires the recording bucket to be empty, sets it private with `audio/mp4` and 2,000,000-byte limits, denies direct client access, and creates service-only functions/tables. Do not add public/read-all/upload-all policies as a workaround. The restrictive Storage policy applies only to `reading-recordings`; existing other buckets are unaffected. SQL migration is not designed to be pasted repeatedly after it has already applied.

Generate a random cleanup secret locally, for example:

```bash
node -e "console.log(require('node:crypto').randomBytes(32).toString('hex'))"
```

Save this outside git in a local file named `.env.recordings`:

```dotenv
FIREBASE_PROJECT_ID=reading-1eb24
RECORDING_CLEANUP_SECRET=YOUR_GENERATED_VALUE
```

Upload the secrets and deploy:

```bash
npx supabase secrets set --env-file .env.recordings
npx supabase functions deploy recording-gateway
```

`SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` are server-provided Edge Function environment variables. They never go in the app configuration. `verify_jwt=false` is deliberate: the function verifies Firebase RS256 tokens itself, including issuer, audience, expiry, iat/auth_time, subject and `role=authenticated`. Never remove that function-level verification.

### 2. Provision the required Firebase claim

Supabase's `authenticated` database role is separate from LiteraC's student/teacher profile role. The supplied command sets only that database claim and preserves other claims. It refuses disabled accounts or an existing conflicting `role` claim. It does not grant teacher/admin status.

On your own computer, obtain a Firebase Admin service-account credential for `reading-1eb24` using Firebase Console → Project settings → Service accounts. Keep the file outside the repository and never share it in chat. Set its path in **Windows Command Prompt**:

```cmd
set GOOGLE_APPLICATION_CREDENTIALS=C:\private\reading-admin.json
node supabase/admin/provision-claims.mjs --project reading-1eb24 --uid STUDENT_UID TEACHER_UID
```

Get the exact UIDs from Firebase Authentication → Users. Replace the uppercase placeholders. The command accepts explicit UIDs only (up to 100 per run); no unattended scan of all accounts. It validates the batch before writes, but a network error during writes can leave some users already updated; rerunning the same UIDs safely skips those ready users.

Sign out/in on affected phones to obtain a new token. **Repeat for every newly registered account that needs recording access. Signup is still open, but claim provisioning is not automatic in this milestone.** Do not deploy the Cloud Functions examples from Supabase's documentation for this Spark setup. Token verification uses normal Firebase ID-token validity; immediate revocation of already-issued tokens is not implemented here. Every request also rechecks the Firestore profile and assignment through existing Rules.

### 3. Schedule and verify retention

Accepted audio expires exactly 30 days after the first successful server receipt, including unreviewed audio. Receipt/status includes `expiresAt` and `expiringSoon` during the last seven days; no push notification is implemented. Retries do not restart retention. The ledger retains metadata after object deletion. Unsent local audio must never be deleted by this server policy.

In Supabase Dashboard, enable **Cron (`pg_cron`)**, **`pg_net`**, and **Vault** if not already enabled. In Vault create a secret named `literac_recording_cleanup_secret` containing the same cleanup secret used above. Then run this SQL in SQL Editor:

```sql
select cron.schedule(
  'literac-recording-retention',
  '0 * * * *',
  $job$
  select net.http_post(
    url := 'https://ynmcptplhzfvcwtgabrl.supabase.co/functions/v1/recording-gateway?action=cleanup',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-cleanup-secret', (select decrypted_secret from vault.decrypted_secrets
        where name = 'literac_recording_cleanup_secret')
    ),
    body := '{}'::jsonb,
    timeout_milliseconds := 120000
  );
  $job$
);
```

The job claims up to 20 expired/abandoned files per invocation and processes them with at most ten concurrent workers. With the adapter’s 20-second operation deadlines, two delete/receipt rounds plus the claim call take at most about 100 seconds of I/O waiting, within the configured 120-second HTTP deadline and documented 150-second Free worker limit. Failed leases rotate behind fresh eligible records on later runs. Pending files are abandoned after 24 hours; active five-minute leases are respected. It retries `deleting` records on a later run. Storage is deleted through the API; the ledger frees bytes only after that succeeds. If a worker stops, the next run reclaims the expired lease. Never delete Storage rows using SQL.

Check Cron history **and** the HTTP response in `net._http_response`; Cron success alone means only that an HTTP request was queued. Inspect function logs and the JSON `{deleted,failed}` result. A response with `failed > 0` requires investigation. For a pilot, check this daily; automatic alert delivery and a separate operator dashboard are not implemented.

Vault protects stored secrets; `pg_net` temporarily places decrypted headers in its request queue. Restrict direct database login/access to trusted administrators.

### 4. Monitor usage and complete live acceptance

`recording_budget.stored_bytes` includes in-flight reservations, not just accepted files. Capacity starts at 1,000,000,000 bytes. API receipts report `usage.storage` and `usage.egress`: normal below 70%, warning from 70%, urgent from 85%, blocked from 90%. A new reservation may reach exactly 90% but cannot exceed it. Existing identical retries do not reserve twice. The separate UTC-month download budget is 1,000,000,000 bytes, counting twice the file size conservatively for gateway transfers. Failed downloads may still consume the application budget. Upload reconciliation downloads are metered too.

These are **application counters**, not authoritative Supabase organization meters. Check Dashboard Usage for actual Storage, database, function invocations and egress; other projects, non-audio traffic and failed/abusive requests can consume provider quotas too. Stay on Free. The gateway fails closed on quota/service failure, and the UI preserves unsent local files. No system can promise uninterrupted availability within free quotas.

Before enabling recording UI, verify on the hosted project:

1. Existing student/teacher login, signup, reading and offline work still function, including without an audio claim.
2. An authenticated claimed student can upload only for their actual Firestore assignment; a teacher can read their assigned student's audio. Another student/teacher, expired token, wrong-project token, missing claim, missing profile, and missing assignment are denied.
3. Direct Storage upload/list/download with the publishable key plus a student token is denied. The bucket has no public URL access.
4. Actual Android-produced M4A files are accepted. Video, fragmented MP4, malformed files, >2 MB and >180-second containers fail. Declared metadata is not independent-reading verification.
5. Repeat the same take upload after interruption; exactly one object/receipt remains. Different bytes for the same take are rejected. For assessed retakes and delayed old files, also complete the additive acceptance in READ_ALOUD.md.
6. Lower the application budget in the test project to exercise 70/85/90%, parallel reservations, egress blocking and UTC-month rollover. Restore the intended limits afterward.
7. Using a disposable test recording, move `expires_at` into the past with administrator SQL; run the cleanup job, confirm object deletion plus a retained `deleted` ledger row and reduced stored-byte count. Simulate failed deletion; the reservation must remain until a later successful deletion. Test a stale upload lease and a 24-hour abandoned reservation.
8. Confirm the hourly schedule, Vault secret, Cron history, HTTP response and function logs. Do not call retention active before this check passes.

No hosted acceptance, migration, secrets upload, claim change, cleanup schedule or APK build was performed by the assistant. Automated tests exercise local Postgres semantics, JWT signatures, adapter boundaries and Flutter behavior; they cannot establish your live configuration.

## Local checks and builds

```bash
npm --prefix supabase ci
npm --prefix supabase test
cd supabase
./node_modules/.bin/deno check --node-modules-dir=manual functions/recording-gateway/index.ts
cd ..
flutter pub get
flutter analyze
flutter test
flutter build apk --debug --dart-define-from-file=config/reading-1eb24.json
```

The existing GitHub workflow remains `workflow_dispatch` only. It now runs recording tests along with the existing checks when you explicitly start it. No GitHub build is required just to apply the server migration/function.

## References

- https://supabase.com/docs/guides/auth/third-party/firebase-auth
- https://supabase.com/docs/guides/storage/security/access-control
- https://supabase.com/docs/guides/functions/secrets
- https://supabase.com/docs/guides/functions/schedule-functions
- https://supabase.com/docs/guides/functions/limits
- https://supabase.com/docs/guides/platform/manage-your-usage
- https://firebase.google.com/docs/auth/admin/custom-claims
- https://firebase.google.com/docs/auth/admin/verify-id-tokens
