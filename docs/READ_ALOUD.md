# Read aloud

Implemented on the read-aloud branch; device and hosted acceptance remains outstanding. Read aloud is optional for Grades 7–10. Existing assignments and downloads without `readAloudMode` remain quiz-only and never request microphone access. No cloud deployment or automatic build is part of this change.

## Student and teacher use

A teacher turns on **Read aloud** while assigning a passage and chooses **Assessed** (default, one server-authorized take) or **Practice** (three local takes). Assignment mode is immutable. A teacher can explicitly allow one further assessed take from the student's **Recordings** section. A grant alone leaves completion unchanged; starting the next take makes its audio required.

The passage stays visible with Start recording, Stop and Submit recording. Recording details groups Listen, Pause, practice Select/Discard and take history. Replacement/discard asks for confirmation; session history and unsent bytes are preserved. Assessed takes cannot be discarded to restore allowance. Practice has one uploaded final; use a new assignment for more practice after final acceptance. Demo/unconfigured sessions explain that real recording is unavailable.

Capture is mono AAC-LC, 16 kHz, target 32 kbps, with a 179-second app stop and a strict 2,000,000-byte local cap. The server independently validates the 180-second container ceiling. No pause within a take, background microphone, closed-app sync, automatic fluency score or independent-reading claim is provided. Permission is requested only after Start. Interruption, screen lock, leaving the reader, starting the quiz, logout and account changes end capture. Usable interrupted bytes remain saved; an unusable take still retains history.

A first quiz can start after durable usable audio evidence. Quiz eligibility, answers, immutable submissions and results survive retakes. **Recording pending** or **Retake pending** is separate from quiz state; the quiz result remains available from Open activity. Full completion requires a quiz result and the matching current required accepted audio receipt. A delayed older take cannot replace a newer ordinal. An accepted receipt continues to satisfy historical completion after expiry/deletion, including a legacy receipt with no invented take count.

**Saved work → Audio** shows local takes and recovery errors even if cloud data fails. Sync now drains queued audio and quizzes; foreground retries run only while open. Explicit Submit freezes a payload and every retry uses the same take ID. A timed-out call is uncertain, not a rejection. Unsent/corrupt audio is never removed on logout, quota failure, network failure or receipt-save failure. Only a matching durably saved accepted receipt permits explicit **Remove received copy**. Clearing app data or uninstalling can remove unsent local work.

Teacher Student progress → selected student → Recordings groups audio by assignment. Review offers private Play/Pause, take history and explicit Save feedback (including empty feedback) to mark Reviewed. Unsaved feedback warns on exit. Per-take feedback remains when a retake starts. Retry permission names the student/assignment and persists a UUID in account-scoped local work **before** the request. After timeout/reopen, Retry grant reuses that UUID; no new grant is issued while the outcome is uncertain. Damaged grant records are preserved and disable issuing another identity. A new UUID is allowed only after a confirmed previous grant was consumed by a higher ordinal.

Playback uses private temporary files, cached only during review and cleared on route exit, lifecycle suspension, logout and account changes. Legacy audio uses its existing no-take download endpoint; no fake take identity or count is created. Expired/deleted audio shows Unavailable with receipt/history and feedback intact. Legacy files have no per-take review record and therefore no per-take feedback editor.

## Owner deployment: additive upgrade

These are reviewable operator instructions, not executed cloud changes. Stay on Firebase Spark and Supabase Free; no Firebase Functions or billing upgrade is required.

1. Back up/inspect the deployed recording ledger and migration history. If `202610280001_recording_foundation.sql` is already installed, apply **only the pending additive `202610280002_read_aloud.sql` migration**. Do not rerun the initial empty-bucket migration, recreate the bucket, zero usage counters, rewrite existing object paths or erase receipts/deletion leases. Standard `supabase db push` uses migration history; inspect its pending list before approving. Never paste the foundation SQL repeatedly. For a genuinely new empty project, apply the initial foundation then the additive migration in order.
2. Apply the reviewed Firestore Rules from this branch (`firebase deploy --only firestore:rules --project reading-1eb24`). Rules allow only optional `practice`/`assessed` mode on new assignments, preserve immutable modes and keep existing missing-mode assignments valid. Rules and gateway must be upgraded together before enabling the client UI.
3. Deploy the reviewed `recording-gateway` (`npx supabase functions deploy recording-gateway` from a linked owner environment). Preserve Firebase RS256 token verification, project/issuer/audience checks, server-only service key, assignment/profile ownership checks and the private bucket. No public URLs or permissive Storage policy are needed. See [API contract](READ_ALOUD_API.md) and [foundation operator setup](RECORDINGS.md) for secrets/linking.
4. Provision the existing `role=authenticated` claim for the exact student **and teacher** UIDs that need recording. Newly registered users still require this manual administrator action: `node supabase/admin/provision-claims.mjs --project reading-1eb24 --uid STUDENT_UID TEACHER_UID`, with `GOOGLE_APPLICATION_CREDENTIALS` pointing to an owner-held credential outside git. It preserves other claims and grants no teacher profile role. Sign out/in on affected devices. Do not share the credential in chat or add it to the app.
5. Confirm the existing hourly Cron/pg_net/Vault retention job and cleanup secret. Accepted objects expire 30 days after original receipt; seven-day expiry notices are in-app. History/feedback/receipts survive deletion. Verify Cron history **and** HTTP response/function logs; a queued HTTP request alone is not proof of cleanup. See RECORDINGS.md for exact scheduling SQL. Retention deployment is still required; no automatic alerts or pushed expiry messages are added.
6. Monitor both application storage/egress budgets and Supabase Dashboard Usage. Thresholds are 70% warning, 85% urgent and 90% blocked. These app counters do not establish provider-wide free quota availability. Quota failures retain local work; never bypass quotas or reset counters to force an upload.

## Native Android setup and manual build

Use Flutter 3.38.5, Java 17 and the pinned lockfile. `tool/bootstrap.sh` generates Android files only when absent, then always applies `tool/configure_android.py`, including `android.permission.RECORD_AUDIO` to existing scaffolds. Do **not** run `flutter create .`. Native package versions remain pinned; do not upgrade dependencies to work around environment setup.

On this user's Windows Git Bash installation, `python3` is a Microsoft Store alias and `py` is the working Python launcher. Before bootstrap, define/export this function so all arguments reach the launcher:

```bash
python3(){ py "$@"; }
export -f python3
bash tool/bootstrap.sh
flutter analyze
flutter test
flutter build apk --debug --dart-define-from-file=config/reading-1eb24.json
```

Check the resulting manifest has RECORD_AUDIO before device acceptance. Runtime permission denial must leave reading/quiz-only work usable. No Android foreground recording service is added. The existing manual GitHub workflow remains `workflow_dispatch` only; do not add push/PR/schedule triggers or dispatch a build as part of this task.

Local cached-check commands used in this worktree (the `CI=true` prefix avoids a known SDK metadata detector in this environment):

```bash
CI=true /tmp/literac-flutter/flutter/bin/flutter test --no-pub --reporter expanded
CI=true /tmp/literac-flutter/flutter/bin/flutter analyze --no-pub
CI=true /tmp/literac-flutter/flutter/bin/dart format --output=none --set-exit-if-changed lib test tool
npm --prefix supabase test
./rules-test/node_modules/.bin/firebase emulators:exec --only firestore --project demo-reading-circle 'cd rules-test && npm test'
(cd supabase && ./node_modules/.bin/deno check --node-modules-dir=manual functions/recording-gateway/index.ts)
python3 tool/configure_android_test.py
```

See [local verification results and implementation decisions](READ_ALOUD_VALIDATION.md) for completed checks.

## Acceptance still required

Automated widget/runtime tests use real private temporary files, the production runtime factory and fake recorder/player/API boundaries. They do not access a school account or microphone. The controller owns APK compilation and whole-branch review. A locally compiled APK does not establish hosted policy or real-device behavior.

Before a pilot, the owner must verify on a disposable project/account/device:

- Native microphone allow/deny/permanent deny; actual AAC encoder output and 179s padding; 2 MB cap; low-end phone Play/Pause; phone call/audio focus, screen lock and app background stop; process kill/restart recovery. Confirm no background microphone/sync and no shared-gallery audio.
- 320px/200% text on assignment, reader/details, Saved work and review; TalkBack labels/focus; Back/logout during pending start/download, recording and feedback edits. Widget coverage checks constrained layouts, but does not prove screen-reader or hardware acceptance.
- Existing quiz-only/legacy downloads remain usable. Record/save offline practice only from a complete matching verified download; history remains Unverified. Missing claim, denied Firestore assignment/profile access and other-owner accounts fail closed without losing unsent bytes. Already-issued Firebase ID tokens retain their normal validity; immediate Auth token revocation is not implemented.
- Lost start response reuses its UUID. Same request/duplicate taps/multiple devices do not consume two takes. Failed recorder/start still records the session. Teacher grant double tap/timeout/reopen reuses the persisted grant UUID; after its take starts, another explicit confirmed grant is a new decision.
- Quiz answers/results survive granted and started retakes. Grant alone does not make completion pending; a new start does. Accept newer audio, then late older audio: the newer current final/required ordinal must remain. Expire/delete old audio and retain completion/history/feedback.
- Real claimed student upload and owning teacher download/review work; other student/teacher and direct Storage access fail. Repeat immutable upload and reconcile a lost receipt; preserve bytes when receipt persistence fails. Legacy unexpired files remain privately playable with no take count.
- 70/85/90% storage/egress, lease recovery, download denial and monthly rollover behave as documented. Cron deletes a disposable expired object, retains its receipt and frees counters only after confirmed Storage deletion; simulate failed cleanup and retry.

No hosted migration, Rules/gateway deploy, new UID claims, retention setup, manual phone acceptance or Actions dispatch has been performed by this implementation worker.
