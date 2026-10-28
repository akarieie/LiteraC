# Recording foundation validation — 28 October 2026

## Scope

Private upload/status/download gateway, Firebase token/Firestore authorization, optional Flutter connection, service-only storage/egress ledger, cleanup and local claim provisioning. Recording controls, attempt history, durable audio queue and teacher playback UI are not implemented in this foundation.

## Executed locally

- Flutter 3.38.5 / Dart 3.10.4: **116 tests passed** (existing 112 plus four new client/startup tests).
- Flutter analysis: **No issues found**.
- Dart format check: **48 files, 0 changed**.
- Node 24.22.1 backend suite: **23 tests passed**. JWT tests use real generated RSA signatures; SQL tests run the actual migration/functions against PGlite Postgres with a minimal test Storage schema and roles. PGlite serializes queries; this is not a hosted multi-connection concurrency test.
- Deno 2.5.6 `check` passed for the deployed entrypoint and its imports.
- MP4 validation accepted a locally generated mono AAC/M4A sample made with ffmpeg (reported duration 1064 ms). Synthetic malformed, fragmented, video, zero/over-duration and oversized cases are rejected. This does not establish compatibility with every Android recorder.
- `git diff --check` passed.

Tests were written before their production modules. Initial missing-module/SQL-file failures and the bootstrap missing-method failure were observed. The threshold-warning test specifically failed because receipt usage was absent, then passed after implementation. Failed deletion preserves reservation; first-file/replacement checks, duplicate receipt, wrong-owner requests, account switches and missing configuration are covered.

## Review

Independent read-only review found no Critical issue, one Important MP4 duration bypass and two Minor recovery-test/cleanup-budget findings. The duration issue was reproduced with a genuine 181-second encoded fixture and forged headers (RED), then fixed with required sample tables, chunk bounds and timeline consistency. An additional compressed-timestamp bypass was reproduced (RED), then fixed by checking AAC-LC decoder configuration and frame counts too. Ordinary real AAC with encoder priming remains accepted.

The two other findings were treated as required validation/retention work: real-Postgres lease/recovery tests now cover a stored object with a lost receipt, immediate busy retry, lease expiry, matching and corrupt bytes, and protection against active-upload cleanup. These recovery characterization tests passed against the existing implementation; no falsely claimed RED cycle. Cleanup concurrency and retry fairness were observed failing, then fixed with at most ten workers and rotated failed leases. Final suite 23/23. The original accepted-retry unit test remains, but is no longer the evidence for lost-receipt reconciliation.

No second reviewer pass was requested; fixes were verified through regressions and the complete suites. Review did not establish a hosted-platform contract break; hosted negative checks remain pending.

`npm audit` reports zero vulnerabilities across runtime and development dependencies after pinning Firebase Admin 14.5.0 (Node 22+). The local CLI imports successfully and rejects missing arguments without making an administrator request.

## Not executed

No hosted Supabase migration/function deployment, secret upload, claim provisioning, Cron/Vault setup, actual Firebase/Supabase requests using school accounts, provider quota boundary test, Android APK compilation or physical-phone acceptance. No GitHub workflow dispatch or merge. The deployment and hosted negative/retention checklist is in `docs/RECORDINGS.md`.

Manual claim provisioning is deliberate for this pilot foundation: each new recording user requires an explicit administrator command and refreshed Firebase token. No automatic claim provisioning or push expiry alerts. Gateway budgets measure only its own audio transfers/reservations; provider dashboard usage remains authoritative.
