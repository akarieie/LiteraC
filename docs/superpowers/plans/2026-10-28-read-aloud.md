# Read-aloud Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox syntax for tracking.

**Goal:** Teacher-selected passage recording, honest take history, durable foreground audio sending and private teacher playback/feedback.

**Architecture:** Extend the existing gateway/ledger additively for sessions, grants and reviews. Keep Firebase assignments authoritative. Add an account-scoped persistent audio runtime behind recorder/player interfaces, and integrate it into existing reading/Saved work/student-detail surfaces.

**Tech Stack:** Flutter 3.38.5/Dart 3.10.4, Firebase Spark, Supabase Free/Deno/Postgres, compatible pinned record/just_audio packages, existing local WorkStore patterns.

**Spec:** docs/superpowers/specs/2026-10-28-read-aloud-design.md (approved in chat).

## Global Constraints

- Grades 7–10; zero billing; no Firebase Functions; manual-only GitHub builds; no deployment or merge.
- Teacher selects optional immutable `readAloudMode` (`practice` or `assessed`); missing means quiz-only. Existing assignments/downloads retain behavior.
- Assessed one server-issued take by default, teacher grants one more; practice three local takes with offline starts explicitly unverified.
- Capture mono AAC-LC 16 kHz, target 32 kbps; stop at 179 seconds; cap 2,000,000 bytes. Keep server 180-second validation.
- Preserve unsent audio and all take metadata across interruption/logout/network/quota failure. Upload retries reuse take ID.
- No automatic fluency/independence claims. No background recording or closed-app sync.
- Preserve quiz eligibility/results through retakes; late old audio never replaces a newer ordinal. Starting a retake makes its audio required; permission alone does not.
- Keep private access, 30-day audio expiry, seven-day notice, 70/85/90% quota states, and legacy file/counter/receipt compatibility.

## Review Focus

- Lost start/upload receipts, duplicate grants and multi-device starts never consume two takes or regress current-final ordering.
- Crash/failure at file/metadata/receipt boundaries cannot claim saved/received work or delete the only unsent recording.
- Permission denial, interruption, audio focus/lifecycle and account switch stop capture/playback and isolate files/results.
- Offline history remains explicitly unverified; imports cannot become assessment authorizations or erase prior events.
- Quiz-only/legacy downloads remain compatible; required audio completion and quiz result remain distinct during retakes/expiry.

### Task 1: Assignment modes and trusted take/history/final APIs

**Files:** Modify lib/domain.dart, lib/demo_repository.dart, lib/firebase_repository.dart, lib/offline_models.dart, firestore.rules; create supabase/migrations/202610280002_read_aloud.sql and focused server modules under supabase/functions/recording-gateway/; modify gateway/backend adapters. Create docs/READ_ALOUD_API.md and focused tests under supabase/test/, test/ and rules-test/.

**Produces:** `ReadingTask.readAloudMode` nullable String and optional named `readAloudMode` on repository `assign`. Mode serializes through every task/download path without changing passage signatures or treating missing mode as enabled.

**Gateway contract:** Existing assignment/action query and Firebase authentication remain. Actions `start` (POST JSON requestId UUID), `sync-takes` (POST device offline practice histories), `transition` (POST takeId/sequence/state/device time), `takes` (GET), `grant-retry` (POST requestId UUID, teacher only), `review` (POST takeId/feedback, teacher only). `upload/status/download` accept optional `take` query UUID for new take-associated audio; preserve legacy behavior for existing files. Authorize modes from Firestore and identity from caller profile/assignment; never client roles/ownership.

**JSON interfaces:** History `{assignmentId,mode,requiredTakeId,currentFinalTakeId,remainingStarts,takes}`. Take `{id,ordinal,origin,state,sequence,startedAt,deviceStartedAt,feedback,reviewedAt,receipt}` where origin online/offline, times nullable ISO strings, receipt nullable existing RecordingReceipt JSON. Start returns the authorized Take; repeated requestId returns same take. Upload returns the matching receipt plus takeId. Document exact finalized shapes/error codes in READ_ALOUD_API.md; Tasks 2/3 consume that file.

**Invariants:** atomic online allowance/current-authorization locks; idempotent start/grant; retry supersedes older authorization but preserves delayed-upload eligibility; final pointer uses highest accepted ordinal. Teacher grant alone leaves required take unchanged; a new start updates it. Practice import remains unverified and preserves records; bound request sizes/history to protect free metadata quotas and report explicit errors rather than silently dropping history. Additive migration preserves foundation files/counters/paths, with legacy file records explicitly lacking an invented take count. Existing reserved leases/cleanup continue functioning.

- [x] Write/run failing tests for mode serialization/rules, multi-device/duplicate start, grant double tap, offline import escalation/limits, out-of-order final receipt, feedback ownership and migration with existing foundation audio.
- [x] Implement models/migration/gateway and API documentation.
- [x] Run complete backend and Flutter suites, analysis and focused Firebase Rules emulator tests when available; commit and write a report with RED/GREEN evidence.

### Task 2: Native recorder/player and durable audio runtime

**Files:** Create lib/read_aloud_models.dart, lib/read_aloud_api.dart, lib/audio_work.dart, lib/audio_capture.dart, lib/audio_playback.dart, lib/read_aloud_runtime.dart, lib/read_aloud_scope.dart; modify lib/recording_service.dart, pubspec.yaml/lock and tool/configure_android.py; add focused test files.

**Consumes:** Task1 task mode and documented gateway shapes. Existing RecordingService remains account-token owner; extend it for JSON actions/optional take query without breaking its legacy tests.

**Produces:** `ReadAloudApi` interface with `history`, `start`, `syncOffline`, `transition`, `grantRetry`, `review`, `upload`, `download`; all carry explicit userId/assignmentId and applicable takeId. Models mirror API JSON and preserve receipt/expiry/usage fields. `AudioCapture` interface has permission/start(path)/stop/dispose plus interruption notification; `NativeAudioCapture` uses compatible record package. `AudioPlayback` exposes play(path),pause,stop,dispose and playing-state stream; native player uses just_audio.

`AudioWork` persists scoped metadata plus private files, supports read/list/write/recover/explicit received-copy removal. Atomic saves, stable random UUIDs, path containment and account/project scope are mandatory. Tests inject directories and recorder/API/player interfaces; no real microphone or school account.

`ReadAloudRuntime` is a ChangeNotifier per verified project/account, owns foreground queue and task-local sessions, exposes `load(task)`, `start(task)`, `stop(task,{interrupted})`, `select/submit/discard(task,takeId)`, `syncNow()`, `setForeground(bool)`, `stopCapture()` and `dispose()`, readable local takes/status and durable-candidate state per task. It must provide a convenient typed assignment snapshot for Task3 rather than expose private store internals. Runtime calls server for assessed start before capture, reconciles lost requestId, persists local state before capture/confirmation, preserves ended sessions after restart and only retries explicitly submitted immutable payloads. Offline practice may use cached task mode; server sync never labels it verified. At most one actual microphone session per runtime.

`ReadAloudScope` holds one runtime per repository/session (reuse existing Expando-scope pattern), attaches after verified Home login with ReaderUser, deactivates/ends capture on logout/account change. It must expose injectable factory/dependencies through normal production interfaces for widget tests. Demo mode is explicitly labelled unavailable for real microphone/server operations, not connected to the school backend.

- [x] Write/run failing tests for permission denial, failed local save, lost start response, stop/interruption/restart, per-account isolation, local three-take limit, offline labels, immutable upload retries, receipt-save failure, uncertain timed-out request isolation and confirmed-copy removal.
- [x] Implement recorder/player, persistent runtime and typed API; add RECORD_AUDIO to reproducible Android bootstrap and pin compatible dependencies (do not upgrade Flutter).
- [x] Run full Flutter suite/analysis/format and server regression suite; commit/report. Deliver precise public runtime API in report for Task3.

### Task 3: Student and teacher UI, completion and integration

**Files:** Create lib/read_aloud_panel.dart, lib/read_aloud_saved_screen.dart, lib/recording_review_screen.dart; modify lib/screens.dart, lib/core_widgets.dart, lib/saved_work_screen.dart, lib/outbox_scope.dart only if necessary; update docs/READ_ALOUD.md and deployment/validation docs; tests for UI/integration.

**Consumes:** Task2 API/runtime/player interfaces and Task1 modes/history. Avoid native plugins in widget tests through provided production interfaces.

**Produces:** Assignment Read aloud switch plus assessed/practice selector; concise recording panel under reading title, passage visible while recording, timer and grouped secondary controls/history; Start quiz gated by durable-candidate evidence once, with quiz work preserved across retakes. Home wires foreground/sync/logout and shows read-aloud receipt pending separately from quiz state. Saved work groups queued audio under existing submissions surface or a labelled Audio section; explicit Sync now and corruption/unsent-preservation messages remain accessible on cloud errors. Teacher StudentDetail has assignment-grouped Recordings; review page private playback/history, explicit save feedback, idempotent retry grant and expiry/usage states. Account exit/lifecycle stops player/mic; temporary teacher audio removed on exit/logout. No new top-level nav tab.

- [x] Write/run failing tests for teacher-mode assignment, quiz-only unchanged, read-aloud controls, durable-save quiz gate, interruption/permission errors, pending-audio completion, preserved quiz result on retake, teacher playback/feedback/grant isolation and expired audio.
- [x] Integrate all flows with minimal copy and existing theme. Verify 320px/200% text and grouped controls; update docs with additive migration/Rules/native APK and hosted acceptance steps.
- [x] Run full Flutter/backend/rules suites, analysis/format, Android compilation if local SDK permits; record unavailable checks honestly. Commit/report, then controller performs whole-branch review and updates existing draft PR15 without automatic merge/deployment/build dispatch.
