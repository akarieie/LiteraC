# Publishing navigation implementation plan

> **For agentic workers:** Use superpowers:executing-plans for this single bug fix.

**Goal:** Keep the material editor open during publication and restore navigation after failure.

**Architecture:** Apply the existing quiz and signup PopScope pattern to MaterialEditor. Preserve publication, draft cleanup and error handling.

**Tech Stack:** Flutter 3.38.5, Dart, Flutter widget tests, GitHub Actions.

**Spec:** User-approved review recommendation: block Back while publishing and add regression coverage.

## Global constraints

No Firebase schema changes or new dependencies. Work on a separate fix branch. Do not merge automatically.

## Review focus

System Back and app-bar Back while publishing; success closing the route; failure preserving the draft and restoring Back; no duplicate publication through reopening.

## Task 1

Modify lib/screens.dart and test/recovery_test.dart.

- [ ] Add delayed-publication widget tests for success and failure. Exercise both Back paths while pending, then verify completion or recovery.
- [ ] Run tests against the unchanged editor in CI; expect navigation assertions to fail.
- [ ] Wrap the editor in PopScope with canPop controlled by busy. After successful publication and cleanup, clear busy, allow a frame for PopScope to update, then close if mounted.
- [ ] Run full CI including format, analysis, all widget tests, rules tests and both APK builds.
- [ ] Request independent code review and open the fix PR for user review.
