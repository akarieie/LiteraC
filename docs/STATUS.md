# Implementation and verification — 18 October 2026

## Current milestone

A functional Flutter prototype with student and teacher roles in one app. The student reads an original sample passage, completes a quiz, and reviews results. The teacher manages classes, publishes teacher-authored passages for Grades 7–10, assigns them and reviews results. Firebase-connected code is included; configuration and deployment remain with the selected school project.

This is not the full version described in the specification. Separate Android apps, automatic recommendations, saved reading position, teacher feedback notes, assessment comparability, and reliable offline handling remain future milestones. Demo materials are not validated grade-level assessments.

## Verified in this environment

- Flutter 3.38.5 / Dart 3.10.4 dependency resolution; Flutter and npm lockfiles included.
- Flutter static analysis: no issues after style fixes.
- Four Flutter tests: incomplete-answer rejection and scoring/idempotency; teacher visibility after role switch; Grade 10 authoring/assignment; student reading-to-quiz-to-results UI flow.
- Three TypeScript grading tests passed after compilation.
- Four Firestore Rules emulator tests passed: ownership reads, restricted keys, role/score write prevention, constrained queries.
- One direct callable-handler integration test passed against the Firestore emulator: anonymous/role restrictions, class creation, enrollment approval, publishing, assignment, scoring and retry idempotency. This invokes handler logic directly and does not test HTTP token verification.
- Login, student home, passage and teacher overview rendered and visually reviewed at 430 × 932. Screens in `previews/` are actual Flutter test renders with Roboto and Material Icons loaded for inspection.
- Workflow YAML parses successfully. Android scaffold generation and custom signing/manifest patching ran locally.

## Not verified or activated

- No Android APK compiled locally: the Android SDK is absent. Android compilation is configured for GitHub-hosted CI and remains unverified until the first workflow run.
- No real Firebase project or authentication provider configured; no cloud functions deployed.
- No live cross-device test. In-memory demo role switching and emulator backend logic were tested.
- GitHub Actions workflows have not run on a repository. No remote repository selected or modified.
- No keystore, signed release, backend deployment or tester distribution performed.
- Full Functions HTTP emulator startup was blocked by this workspace's Unix socket restriction. Direct handler tests are the documented alternative; real-device authentication and callable transport need a configured integration environment.

## Next verification after repository and Firebase setup

Run the CI workflow. Download the demo APK and install on an Android device. Then configure a development Firebase project, provision two accounts, deploy the backend, and repeat the teacher/student workflow on two devices. Set pilot secrets and signing keys only after this development check passes.
