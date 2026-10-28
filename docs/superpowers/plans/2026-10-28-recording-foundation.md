# Recording Foundation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox syntax for tracking.

**Goal:** Provide a secure, bounded private audio gateway and Flutter connection without changing existing reading flows.

**Architecture:** A Firebase-token-authenticated Supabase Edge Function rechecks Firestore ownership. Postgres serializes storage/egress reservations and leases; only the gateway accesses Storage. Flutter initializes a separate client without a Supabase login.

**Tech Stack:** Flutter 3.38.5, Firebase Auth/Firestore, Supabase Flutter, Deno/TypeScript, Postgres, Node tests/PGlite.

**Spec:** docs/superpowers/specs/2026-10-28-recording-foundation-design.md

## Global Constraints

- Free Supabase and Firebase Spark, zero billing; manual GitHub builds only.
- 180 seconds, 2,000,000 bytes, audio-only unfragmented MP4; one immutable final per assignment.
- Storage budget 1,000,000,000 bytes; 70/85/90% thresholds; 30-day expiry and seven-day warning.
- No recording UI, attempt counting or retakes in this foundation. No administrator keys in the app.

## Review Focus

- Wrong-project/expired/unclaimed tokens and unauthorized assignment access fail before Storage I/O.
- Duplicate/replaced audio, lost receipts and upload/cleanup overlap preserve the first accepted object.
- Quota races, failed deletion and expired cleanup leases never release bytes prematurely.
- Malformed/fragmented/video containers and dishonest Content-Length cannot bypass body/duration limits.
- Offline startup, account switch and missing Supabase configuration preserve reading and isolate tokens.

### Task 1: Gateway and durable quota ledger

**Files:** supabase/functions/recording-gateway/{gateway,auth,mp4,backend,index}.ts; supabase/migrations/202610280001_recording_foundation.sql; supabase/test/*.test.ts; supabase/{package.json,deno.json,config.toml}.

**Interfaces:** `createGateway(deps): (Request)=>Promise<Response>` consumes token verification, Firestore reads and backend persistence. Ledger RPCs reserve/begin/finish/read/meter/cleanup. Storage path is server-generated UUID plus .m4a.

- [x] Write and run failing JWT, MP4, request and real SQL tests for the Review Focus.
- [x] Implement the gateway, REST adapters and restricted SQL ledger.
- [x] Run `npm --prefix supabase test` and Deno type checks; commit.

### Task 2: App connection and trusted claim provisioning

**Files:** lib/recording_service.dart, lib/main.dart, pubspec.yaml/lock, config/reading-1eb24.json; test/recording_service_test.dart; supabase/admin/{provision-claims.mjs,claims.mjs}; supabase/test/claims.test.ts.

**Interfaces:** `RecordingService` wraps a SupabaseClient and an account-scoped token callback; upload/status/download authenticate the active Firebase user for every call. Admin `provisionClaims(auth,uids)` sets only authenticated, preserving unrelated claims and refuses a conflicting existing claim.

- [x] Write/run failing client account-switch/configuration and claim provisioning tests.
- [x] Add optional connected-build initialization and a typed gateway client; add explicit UID-only local Admin CLI.
- [x] Run Flutter full tests/analyze/format plus backend suite; commit.

### Task 3: Deployment guide and review

**Files:** docs/RECORDINGS.md, docs/superpowers/plans/2026-10-28-recording-foundation-validation.md, existing manual CI workflow.

- [x] Document migration, local private credential handling, claim refresh, function secrets, hourly Cron/Vault, usage checks and live negative/retention tests.
- [x] Add backend tests to the existing manually dispatched workflow; no new trigger.
- [x] Obtain independent whole-branch review, address important findings with regression tests, rerun checks and prepare a draft PR (publication recorded in validation). No deployment/build dispatch/merge.
