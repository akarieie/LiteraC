# Read-aloud verification — 31 October 2026

The final implementation passed scoped whole-branch re-review, the full Flutter suite and a clean Android debug APK rebuild. No cloud deployment, merge or GitHub Actions dispatch was performed. This record reports local checks, not pilot acceptance.

| Check | Observed result |
| --- | --- |
| Final full Flutter suite after all review fixes | 192 passed, 0 failed |
| Flutter analyzer | No issues found |
| Dart format (`lib test tool`) | 63 files, 0 changes |
| Git whitespace check | Clean |
| Backend Node/Postgres suite | 38 passed, 0 failed |
| Firestore Rules emulator | 12 passed, 0 failed |
| Deno gateway type check | Passed, using `--node-modules-dir=manual` |
| Python Android configurator test | 1 passed |
| Android Gradle configuration | Passed |
| Android APK compilation | Passed: clean final debug APK rebuild, exit 0, 51.3 seconds |
| APK packaging inspection | ZIP CRC passed; native ELF sections/segments fit files; label LiteraC; RECORD_AUDIO present; allowBackup false |
| Independent UI and whole-branch review | Approved; all three whole-branch findings addressed, no new confirmed issues |

The final Flutter command was `CI=true flutter test --no-pub --reporter expanded`; its output ended `+192: All tests passed!`. Analysis used `CI=true flutter analyze --no-pub`. CI mode avoids the Flutter SDK's environment metadata detector in this build environment. Backend, Rules, Deno and Python checks were run separately before the final UI-only changes; those server/rules/configurator sources did not change afterward.

The behavioral coverage is in [runtime tests](../test/read_aloud_runtime_test.dart), [scope tests](../test/read_aloud_scope_test.dart), [UI tests](../test/read_aloud_ui_test.dart), [gateway client tests](../test/read_aloud_api_test.dart), [backend tests](../supabase/test/), and [Rules tests](../rules-test/security.test.cjs). Tests inject recorder/player/API boundaries and use private temporary files; they do not record a real microphone or contact a school account.

## Decisions made during implementation

| Decision | Reason | Cost or limitation |
| --- | --- | --- |
| Sequential implementers and scoped reviews, followed by a whole-branch review | Keep coupled server/runtime/UI interfaces consistent | Additional coordination and review time |
| A cleaned, never-accepted upload may reserve again only for the identical payload; its file UUID/path rotates while take ID stays stable | A delayed old Storage deletion cannot delete new bytes | Clients must reconcile by take ID, not a pending file UUID |
| Use an available review model after a model usage limit | Continue verification without requiring a subscription change | Model choice differs from the original review attempt; test evidence and scoped review remain required |
| Extend the UI task to the existing Submissions Sync now handler and downloaded-result handoff | Both queues must sync and quiz results must survive retakes | Small additional regression surface in existing screens |
| Discover older teacher audio through the existing legacy status/download endpoints | Keep existing receipts/files reachable without inventing take counts | One metadata request per older assignment; no new per-take feedback or retry controls for legacy files |
| Audio Saved work opens questions read-only and retrieves a known result on demand | A stale audio task snapshot must not authorize a second quiz | First quiz starts through Home or Downloads |

Final review corrections also cover a remotely accepted practice final taking precedence over a stale local selection (without deleting local/queued bytes), durable offline-event acknowledgements with no idle foreground requests, and a visible teacher-access/30-day notice before Start.

## Still required before a pilot

Follow the [deployment and device acceptance guide](READ_ALOUD.md). Hosted Firebase/Supabase authorization, additive migration, claims, retention/Cron, quota behavior and real multi-device contention have not been confirmed by these local checks. Real microphone permission/encoder output, audio focus/phone calls, screen lock, process recovery, low-end playback and TalkBack require device acceptance. Existing Firebase ID-token validity applies; immediate revocation of already-issued tokens is not implemented.

Native build observation: the 34.1-second incremental build returned exit 0 and produced an APK, but printed llvm-strip temporary-file section-table diagnostics. The packaged native libraries passed ZIP CRC and ELF section/program-segment bounds checks. I cannot confirm the cause of the temporary-file diagnostics; the final repeat build passed in 21.0 seconds without repeating those diagnostics. These checks do not replace testing on a phone.

Final build diagnosis: verbose Gradle output traced the failure to ApkFlinger.writeZip / IncrementalPackager.updateSingleEntryJars. Generated packaging state referenced a removed temporary asset archive, and stale temporary kernel artifacts were present in generated assets. Only generated application/Flutter compilation caches were cleared; application source and dependency versions were unchanged. The clean application rebuild then passed in 51.3 seconds with exit 0 and no packaging or strip diagnostics. Final APK ZIP CRC, all 10 native ELF library bounds, LiteraC label, RECORD_AUDIO and allowBackup=false checks passed.
