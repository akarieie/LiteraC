# Offline activity library

This milestone adds explicit student activity downloads. The submission-queue milestone adds durable answers and foreground sending; see SUBMISSION_QUEUE.md. Audio recording remains separate.

## Using downloads

1. Sign in while connected and load your assigned activities.
2. Choose Save offline from an activity’s options menu and wait for confirmation.
3. Open Saved work → Downloads in the student workspace. This tab stays available if cloud refresh fails.
4. Choose Read. Passage, vocabulary and questions are stored together. Existing reading-position and answer-draft recovery continues on this device.
5. A previously received result can be saved with the download. Saved results show a timestamp and may be outdated; use Refresh in the options menu for current receipt status and feedback.
6. Remove download in the options menu deletes only the downloaded activity/result. It keeps quiz drafts and reading position.

The connected app stores downloads in app-private SQLite. Demo downloads are memory-only. SQLite is not application-level encryption. Clearing app data, uninstalling or device loss can remove unsynchronized work.

## Accounts

First sign-in, signup and password reset need internet. Offline reopening requires an existing Firebase Auth session plus a previously verified, matching profile snapshot. Server profile lookup has an eight-second timeout before network fallback; permission denial or an invalid profile cannot use this fallback.

Project and user IDs scope both SQLite records and the existing JSON drafts. Another signed-in account cannot access the previous account's downloads. Offline access cannot detect server-side revocation; reconnect before refreshing or submitting.

## Storage and integrity

The bundle contains only student-visible immutable assignment content and an optional released result. Teacher-only answer-key documents are never downloaded by this feature.

Records are validated, checksummed and read back inside a SQLite transaction before commit. Failed replacement preserves the previous committed record. Corrupt downloads appear as unreadable and can be explicitly removed; other downloads remain visible. There is no automatic eviction of answer drafts.

## Remaining milestones

In the student workspace, Submit commits a local queue record before confirming Waiting to send. Foreground retries and Sync now obtain a server-confirmed receipt before Awaiting grading. Closed-app background sync, Supabase storage and audio recording remain separate work.

## Device acceptance checklist

- Download online, enable airplane mode, restart the app and open the complete passage, vocabulary and questions.
- Save answers, restart offline, and verify they restore without showing a false submission confirmation.
- Open a saved result and check its saved timestamp.
- Remove a download, download it again and verify the existing answer draft/reading position survives.
- Switch accounts and confirm download isolation.
- Reconnect and refresh the saved result; test interrupted downloads and low storage.

Use the manual GitHub workflow or local Flutter build for checks and a Firebase APK. No workflow is dispatched automatically by this change.
