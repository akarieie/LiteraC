# Workspace and account management

The signed-in workspace has no navigation Back arrow. Android Back on another main tab returns to Home/Overview; Back on that dashboard leaves the authenticated session in place. Back from a reading page, material editor or Account page still closes that page normally. The login route no longer signs out merely because a child route closes.

Use the top-right Log out icon or Account → Log out. Both require confirmation. The repository must finish sign-out successfully before the workspace closes. Failed sign-out keeps the workspace open and shows a retry message. While sign-out runs, workspace actions are blocked. Canceling the dialog makes no Auth call. Authentication/session persistence is managed by Firebase Auth, not a custom password store.

## My account

Open the Account icon in the header:

- View the signed-in email and Student/Teacher type.
- Edit your display name (nonblank, up to 80 characters) and save. The account header and dashboard update after the server confirms success. A failed save keeps the previous profile.
- Request password reset instructions for the signed-in email, after confirmation. Demo mode disables email sending.
- Log out explicitly. Account type and email cannot be edited here; account deletion is not included.

Firestore allows only the owner's `displayName` field to change. Role changes, new fields, deleting profiles, and edits to another account are denied. New accounts still select a role at registration. Existing roster display names remain the snapshots recorded at enrollment; a personal name edit does not rewrite teacher-owned class documents.

## UI

A shared theme supplies warm white cards, forest-green welcome panels, sage accents, rounded controls and consistent spacing. Student home shows actual completed/pending work, a reading shortcut, and teacher-assigned tasks. Teacher Overview shows actual class/task/submission totals and shortcuts to materials/progress. No streak, improvement score or reading level is invented. Phone layouts are rendered in CI, including a compact 320 × 640 dashboard, Account and the logout dialog.

## Deploy and verify

Merge/pull the PR and deploy updated rules before using name editing. From Windows Command Prompt in the repository root (after the earlier dependency install and Firebase login):

```cmd
rules-test\node_modules\.bin\firebase.cmd deploy --project reading-1eb24 --only firestore:rules
```

Install the new `reading-circle-spark-apk` artifact. No new Firebase service, index or billing plan is required.

On a phone: sign in → press Android Back → verify you remain signed in. Open Reading then Back → Home; open Account then Back → Home. Save a name and reopen the app; check persistence. Cancel logout and verify the session remains; confirm logout and verify the login screen appears. Confirm Back cannot reopen the authenticated workspace afterward. Test reset-email delivery on your actual project. Automated UI/rules tests and APK builds do not replace these live-device checks.
