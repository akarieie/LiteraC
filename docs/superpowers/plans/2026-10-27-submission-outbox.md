# Submission outbox implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox syntax for tracking.

**Goal:** Durable offline quiz submissions with foreground retry and Sync now.
**Architecture:** SQLite outbox stores immutable answer snapshots; one session coordinator invokes a server-only idempotent transport. Student workspace owns lifecycle and shared coordinator; queued quizzes become read-only.
**Tech Stack:** Flutter 3.38.5, Dart, sqflite, Firebase Auth/Firestore Spark; no new dependencies.
**Spec:** docs/superpowers/specs/2026-10-27-submission-outbox-design.md

## Global Constraints
- Automatic retry while open plus Sync now; no closed-app sync or audio.
- One queue record per project/user/assignment; preserve unsent work and existing downloads/drafts.
- Timer 30 seconds; retry delay 5 seconds to 5 minutes; accept only server receipts.
- Existing cloud schema and deterministic assignment submission key remain unchanged.
- Do not dispatch GitHub builds automatically.

## Review Focus
- Timed-out request may still commit: reconcile existing server answers before another creation.
- Account change mid-request must never save a receipt to another account.
- Corrupt rows must not hide healthy queued work.
- Draft removal failure must not erase durable receipt.
- Concurrent enqueue must not replace the first committed answer set.

### Task 1: Durable outbox and coordinator
**Files:** Create lib/submission_outbox.dart, test/submission_outbox_test.dart; modify lib/sqlite_work_store.dart.
**Interfaces:** OutboxEntry stores OfflineDownload snapshot, answers, local ID, completedAt, status, retry count/time, message. SubmissionOutbox(ChangeNotifier) exposes enqueue(task,answers,id), entries(), sync(manual:false,recheck:false), start(), pause(), dispose(); inject WorkSession, transport, isActive, clock. Transport returns SendReceipt or throws SendFailure(code).
- [x] Write tests for immutable enqueue, failed local save, restart/reopen SQLite, retry delay/manual bypass, single-flight sync, stale account, conflict, receipt-save failure and corrupt isolation. Run targeted tests and observe missing behavior.
- [x] Implement validators and transaction-safe first insert; coordinator persists receipt before best-effort draft/download cleanup.
- [x] Run targeted tests then full suite; commit.

### Task 2: Authoritative server transport
**Files:** Create lib/submission_transport.dart, test/submission_transport_test.dart; modify lib/firebase_repository.dart and lib/domain.dart.
**Interfaces:** Add repository sendQueued(entry): Future<SendReceipt>; a server gateway reads assignment/result and atomically returns existing or newly created submission answers. Pure verification helpers compare snapshot/ownership/answers. Demo transport adapts existing immediate grading.
- [x] Write tests for matching/conflicting accepted answers, changed snapshot and wrong owner, late receipt and network classification. Observe failure.
- [x] Implement explicit Source.server reads plus Firestore transaction revalidation, account guards and matching existing answer receipt. No rules/schema changes.
- [x] Run targeted/full tests and commit.

### Task 3: Foreground lifecycle and student controls
**Files:** Create lib/outbox_screen.dart, lib/outbox_scope.dart; modify lib/screens.dart, lib/downloads_screen.dart; test/outbox_screen_test.dart.
**Interfaces:** OutboxScope exposes the workspace coordinator to routed reading/download/quiz screens. Home owns timer/resume/pause, queue screen remains accessible during cloud failure. Quiz queues durable answers before displaying waiting state, restores queued answers read-only. Sync now/recheck display truthful status.
- [x] Write widget tests for failed cloud home queue access, offline queue, immutable reopened answers, Sync now receipt, and read-only accepted work. Observe failure.
- [x] Implement lifecycle wiring, queue/receipt UI, best-effort draft/download status update and memory-only demo label.
- [x] Run format, analysis, full suite; document device acceptance and commit.

### Task 4: Review and delivery
- [x] Fresh independent whole-change review against approved spec; reproduce important findings with failing tests, fix, rerun suite.
- [x] Update design status/user docs and validation evidence, push feature branch and open draft PR. Do not merge or run Actions.
