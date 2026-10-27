# Submission outbox validation

27 October 2026. Branch feat/offline-submission-outbox.

## Automated evidence
- Flutter 3.38.5 / Dart 3.10.4.
- Full suite: 99 tests pass at initial review handoff (83 prior tests plus 16 new tests).
- flutter analyze --no-pub: no issues.
- dart format --output=none --set-exit-if-changed lib test: 41 files, zero changes.
- git diff --check: clean.
- Real SQLite close/reopen test preserves first answers, rejects replacement and keeps the queue after download removal; account isolation checked. Existing transaction rollback/corruption tests remain green.
- Coordinator tests exercise failed local save, network delay/manual retry, foreground timer/pause/resume, concurrent drains, session change during request, receipt-save failure, cleanup failure, corrupt entry isolation, quota retry and unresolved timeout request isolation.
- Widget test exposes the queue during a failed cloud home load and reviews locked answers. Existing end-to-end demo reading test now submits via queue and reviews its persisted graded result.
- Pure transport checks cover immutable activity mismatch and accepted-answer conflict. The actual Firebase transaction has not been exercised against a live project in this session.

## Regression evidence
Tests were authored before the new modules; analysis first reported missing APIs. SDK bootstrap delayed initial Flutter test execution, so this is not a claim that every implementation line had a separately observed failing runtime test. Initial Home queue widget test failed before lifecycle wiring was available. Three subsequent regressions each failed before their fix: graded receipt bundle lacked submitted=true; quota-blocked work did not retry with manual Sync now; a timed-out request overlapped another queued assignment. All are covered in the final green suite.

## Delivery limits
No Android APK compilation or physical-device airplane-mode/restart/reconnect test performed here. No GitHub Actions workflow dispatched. No Firebase deployment performed. No cloud schema/rule changes; Firestore emulator suite was not rerun. Manual device checks are in docs/SUBMISSION_QUEUE.md. Reviewer findings and subsequent verification will be appended before delivery.

## Independent review and fixes
A fresh reviewer read the whole change and current Firestore rules. No Critical issue; two Important findings were accepted: manually refresh accepted receipts for later grading, and resume authentication-blocked work after a fresh session/manual sync. Four regression tests reproduced those failures, then passed after correction. The review's local-save guidance finding was regraded Important against the offline-save contract: a failed queue commit must explicitly say it was not saved. Its widget regression also failed before correction, then passed with answers still editable.

Final verification after the fixes: **104/104 Flutter tests pass**, **analysis reports no issues**, **format checks 41 files with zero changes**, and **git diff --check is clean**. No deferred code findings. The final fix pass was tested; no second reviewer pass was requested.

Review rulings and boundaries:
- Kept the existing repository API through an optional sender interface and one Home-owned coordinator per repository. Normal login routes use the queue; direct standalone programmatic screens retain legacy submission. Cost: a future entry route must attach the coordinator deliberately.
- The local baseline is a source snapshot; all seven modified pre-existing files were hash-checked against remote main1279f6d and matched. Only changed paths are assembled onto the remote feature branch, preserving all other remote files.
- Route-material mismatch requires privileged assignment replacement under current immutable rules. Queue-origin review uses the stored snapshot. If administrative editing is later supported, add route/signature reconciliation before enabling it.
- Timeout is not cancellation. Do not overlap unresolved native requests; permanently unresolved SDK futures require device/integration investigation. Pending work remains saved meanwhile.
- Live Firestore/emulator, Android compilation and phone acceptance remain unverified. Static review found rule compatibility for the new reads/transaction; this is not a deployment or runtime claim.
- Remote delivery and Actions were checked by the implementer, outside the reviewer's local diff. Do not merge or dispatch builds automatically.
