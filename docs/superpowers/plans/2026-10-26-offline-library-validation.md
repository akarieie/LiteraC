# Offline library validation

Date: 26 October 2026
Runtime: Flutter 3.38.5, Dart 3.10.4, Linux.

## Final local checks

- `flutter test --no-pub`: 83 tests passed, zero failures.
- `flutter analyze --no-pub`: no issues found.
- Dart formatting: checked before committing.
- Existing locked dependency versions are unchanged. Eight packages were added for SQLite and its test support.
- No GitHub Actions workflow was dispatched. APK compilation and physical-device tests remain pending.

## Covered behavior

The SQLite tests use a real database, close/reopen it, verify project/user isolation, reject incomplete or mismatched replacement data, simulate an insertion failure with a database trigger, preserve the prior committed record, and expose corrupt entries without hiding healthy ones. Saved result ownership and persistence are checked.

Session tests distinguish network fallback from permission denial, reject account mismatches, prevent restoration after sign-out during a pending lookup, and keep verified online login usable when disk caching fails.

Widget tests cover local reading with cloud methods unavailable, access to Downloads after home refresh failure, refresh failure preserving the saved copy, and download removal preserving answer drafts.

Independent source review found two issues. Regression tests reproduced stale downloaded receipt state after accepted submissions, and missing access to questions for submitted downloads. After correction, result and pending-receipt tests pass; submitted downloads expose read-only questions without a submit action.

## Limits and decisions

The first test attempt could not run because Flutter was absent. A matching local runtime was subsequently obtained, and the checks above were executed without using GitHub minutes. Initial harness issues involving SQLite library loading and UTC/local DateTime equality were corrected before the final suite. The feature's original storage tests were written before implementation, but were not observed failing in that initial unavailable environment; do not describe the entire feature as a complete test-first RED/GREEN cycle.

SQLite FFI tests use the existing system SQLite library on Linux. The dev-only FFI/sqlite3 constraints avoid a separate native-binary download hook; production Android storage uses the sqflite plugin. Android plugin compilation is still unverified in this workspace.

No schema or Firestore-rule changes are included, and rule/emulator tests were not rerun locally for this feature. No new encryption, trusted offline revocation detection, background sync, audio capture or automatic submission is claimed.

Before pilot use, run the manual Firebase APK build on `feat/offline-activity-library` and complete the airplane-mode/restart and account-switching checklist in `docs/OFFLINE.md`.
