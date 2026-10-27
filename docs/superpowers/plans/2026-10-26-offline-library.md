# Offline library implementation plan

> **For agentic workers:** Use superpowers:executing-plans for this approved design.

**Goal:** Download complete student activities and received results for offline reopening.
**Architecture:** Scoped SQLite records hold validated bundles and cached profiles. Existing account-scoped JSON reading/answer drafts remain unchanged. Server reads explicitly authorize download/refresh.
**Tech stack:** Flutter, Dart, sqflite, existing Firebase Auth/Firestore and crypto.
**Spec:** docs/superpowers/specs/2026-10-26-offline-library-design.md, approved by user on 26 October 2026.

## Constraints

Grades 7–10; zero billing; no answer keys in downloads; no outbox/audio in this slice; no automatic GitHub builds. Keep drafts during download removal. Offline profile fallback is allowed only for network failure with a matching signed-in UID.

## Review focus

Account changes during pending operations; corrupt/partial payloads; transaction rollback; cached results mistaken for current results; download removal erasing drafts.

## Task 1 Storage and models

- Write store tests for persistence after reopen, isolation, incomplete payload rejection, rollback and corrupt-record handling.
- Add validated student-visible serialization and SQLite records with checksum/readback inside a transaction.
- Use sqflite_common_ffi for real SQLite tests without a phone.

## Task 2 Repositories and session recovery

- Add explicit server-only download fetch, scoped offline store access and cached-profile recovery.
- Cache a profile only after server verification; reject permission errors and mismatched/signed-out sessions.
- Preserve existing draft scoping and implement demo storage separately.

## Task 3 Downloads UI

- Add Downloads access outside the cloud-loading body and activity download actions.
- List locally, open passage/questions/results without cloud calls, refresh explicitly, and confirm removal.
- Label saved result times and local draft status. Block retakes of known submitted downloads.
- Add widget tests for local reading, failure visibility, removal preserving drafts and offline workspace access.

## Verification

Run targeted tests, full Flutter tests, format and analysis when a local Flutter runtime is available. Leave runner execution to the user's manual choice. Request independent source review before updating PR 11.

## Execution result

Implementation and regression corrections are complete in code. All 83 local Flutter tests pass and analysis is clean; see the validation record beside this plan. Android compilation and physical-device acceptance remain pending. GitHub builds remain manual.
