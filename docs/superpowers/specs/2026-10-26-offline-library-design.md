# LiteraC offline activity library design

Status: approved by the project owner on 26 October 2026; implemented in the feature branch, pending Android and device acceptance. No Actions runs were dispatched.

## Intent and approved scope

Implement the next milestone from LiteraC Project Specification version 1.5, sections 11 and 17: explicitly download complete activities, reopen them after an offline restart, and display saved results. Target Grades 7–10 and retain Firebase Spark with zero billing. The separate submission outbox and Supabase audio milestones follow this work.

## Approaches

1. Rely on Firestore cache alone. This gives no explicit, verified download inventory, so it does not meet this milestone.
2. Use app-private SQLite for downloaded bundles, profile snapshots and received results, while retaining existing JSON answer/reading drafts. Recommended: one transaction can replace a complete download and provides a base for the later outbox.
3. Extend the existing JSON draft files for downloads. Smaller initial change, but defers the transactional database already specified for offline work and needs migration for the outbox.

The database choice is a proposed implementation decision, not a previously approved package choice. Select compatible Flutter SQLite dependencies during implementation; add no cloud billing service.

## Student experience

- Add a Downloads action to the student workspace app bar. It remains accessible when cloud refresh fails, and does not change the existing navigation tabs.
- Each assigned activity offers Download for offline. Require a successful online read of its immutable assignment snapshot before saving it.
- Download the passage, vocabulary, all questions/options, grade, language, difficulty, assignment/material identifiers and due date as one bundle. Never fetch teacher-only answer keys into the download store.
- Show Downloading while work is pending. Validate the payload and read it back inside the transaction; show Downloaded only after that verified transaction commits.
- Downloads lists activity titles, saved time and availability of a saved result. A downloaded item opens its passage without a cloud request.
- Existing reading-position and answer-draft recovery continues through the same task ID and content signature. Label answers Saved on this device, not Submitted.
- A saved result opens locally with its saved timestamp and a notice that it may be outdated. Refresh requires connectivity and current server authorization.
- Remove download requires confirmation. It deletes the downloaded activity/result only; it preserves answer drafts and reading position. It must not remove any future unsent outbox entry or audio.
- Explain that uninstalling or clearing app data removes downloads and unsynchronized drafts.

## Accounts and restart

First sign-in, signup and password reset remain online. Persist a minimal profile snapshot only after successful authenticated profile loading. Offline reopening requires an existing Firebase Auth session and a matching cached project/user profile.

Use cached profile fallback only for a network/unavailable error. Permission denial, an invalid profile, a signed-out Firebase session or an account mismatch must not silently unlock cached work. Offline access cannot confirm server revocation; show the last profile-verification time. Recheck authorization before online refresh or submission.

Every database read and write is scoped by Firebase project and UID. Preserve the existing project/UID-scoped WorkSession for JSON answer and reading drafts; task ID and content signature are additional keys, not substitutes for account scope. Do not import any unscoped legacy files into a signed-in account. Sign-out closes the active library session; signing in as another account cannot list, read, refresh or delete the previous account's downloads. Never store passwords, privileged keys or service-role credentials.

## Storage and integrity

Keep the database in app-private storage. This milestone does not claim encryption at rest beyond platform protections. Do not change Android backup policy.

Each record stores a schema version, project/UID, assignment/material IDs, content signature, complete student-visible payload, optional received result and a local saved timestamp. Validate field types, question completeness, matching student/result IDs and content signature before exposing a saved record.

Validate the input first, then replace and read back the complete download within one transaction; throw and roll back before commit on validation failure. Failure, low disk space or interruption before successful commit must leave an older complete copy available, or no downloaded item if none existed. Later corruption is reported as unreadable, not promised recoverable from a discarded previous version. Partial bundles must never appear as Downloaded. Preserve unreadable data for an explicit repair/removal action rather than silently presenting a partial passage.

Refresh updates the saved result and receipt status after authorized server reads. Keep immutable content/version identity; reject a mismatched replacement with a clear redownload action. Device saved timestamps are not trusted submission or completion times.

## Limits for this milestone

No background sync, automatic submission, durable outbox, microphone recording, Supabase upload, automated grading or teacher offline publishing. Manual Submit still requires the existing online receipt path; failed submission retains the local draft. Do not describe download completion as assignment completion.

No automatic eviction of drafts or unsent work. Report database/storage failures clearly. Download size management and the outbox's transactional writes must be reviewed together in the following reliability milestone.

## Implementation boundaries

- New offline models and SQLite store: validate and atomically persist complete bundles and scoped profiles/results.
- Repository interface plus Firebase/demo implementations: explicit online download and authorized refresh; local listing/opening separated from cloud methods.
- New Downloads screen and narrow workspace/assignment actions: local access must work despite home refresh errors.
- Authentication restoration: matching cached-profile fallback for network failures only.
- Keep Firestore rules and cloud schema unchanged unless implementation reveals a concrete need requiring separate review.
- Keep GitHub workflows manual. Do not dispatch builds or tests without the user's manual choice.

## Acceptance and verification

1. Download an activity online, restart offline and read the entire passage, vocabulary and all questions.
2. Save quiz answers offline, reopen the downloaded activity, and verify drafts survive; no false submission receipt appears.
3. Open a previously downloaded result offline and see its saved timestamp.
4. Interrupt a download or simulate disk failure; no partial Downloaded item appears and the prior verified bundle survives.
5. Switch accounts/projects; verify strict library isolation, including removal and profile fallback.
6. Remove a download; confirm answer drafts and reading recovery remain intact.
7. Simulate unavailable network versus permission denial; only the network failure permits matching cached-profile restoration.
8. Refresh a revoked assignment, corrupt bundle or mismatched result; show a recoverable error without overwriting valid unrelated work.
9. Run local model/store/widget tests first, then the full suite and analysis when a Flutter runtime is available. If it is unavailable here, leave verification explicitly pending and let the user choose a manual checks-only GitHub run. Physical-device airplane-mode/restart testing remains required before calling offline support pilot-ready.

## Review decision

The project owner approved this first slice and SQLite approach. The existing project plan remains authoritative; implementation evidence and remaining device checks are recorded in docs/superpowers/plans/2026-10-26-offline-library-validation.md.
