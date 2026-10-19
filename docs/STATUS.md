# Spark migration status — 18 October 2026

The earlier login/core milestone was merged in PR #2 and the user reported that the demo APK worked on their phone.

This milestone replaces the connected backend with direct Firestore client operations and Security Rules. Students submit immutable answers; teacher-device grading runs when the owning teacher opens/refreshes the workspace. The uploaded configuration matches `reading-1eb24` and package `edu.readingcircle.reading_practice`. No billing-dependent Cloud Functions are active.

## Validation scope

CI covers formatting, analysis, Flutter behavior/grading/pending-state tests, rendered screens, client-SDK rules/integration tests, and demo plus connected Android compilation. Consult the PR's latest Actions run for results; a passing emulator test/build is not a real-cloud test.

No live Firebase authentication, database/rules/index deployment, school-account provisioning, cross-device persistence, reset-email delivery, signing, or tester distribution has been performed from this workspace. The project owner must complete the console/CLI steps in FIREBASE.md, then run the two-device checklist.

Separate role APKs, reliable offline queues, saved drafts/bookmarks, teacher messages, retakes, validated reading-level assessments, and background/server grading remain outside this milestone. Existing Functions-era database records are not migrated.

## Signup milestone

The user reports connected login is working after their project setup. This workspace has not independently observed their live console/device. The signup update adds open Student/Teacher registration, immutable self-profiles and recovery for interrupted Auth/Firestore setup. Consult the signup PR/CI for automated validation. Fresh account creation on the real project remains a manual device check. No live rules deployment is performed from this workspace.
