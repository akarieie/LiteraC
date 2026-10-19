# Firebase Spark setup — reading-1eb24

This version uses Firebase Authentication and direct Cloud Firestore access. **No Cloud Functions, Cloud Run, Cloud Storage, paid APIs, or billing account are required by this app.** Keep the project on Spark; do not enable billing. Free quotas still apply and requests can fail when a quota is exhausted. Firebase client configuration in `config/reading-1eb24.json` is public app configuration, not an administrator credential.

## Console setup (project owner)

1. Select `reading-1eb24`. Confirm the plan is Spark and no Cloud Billing account is linked.
2. Enable **Authentication → Sign-in method → Email/Password**.
3. Create a **Cloud Firestore Standard edition, `(default)` database**, in production mode. Choose the location for your school before creating it; this is a project decision.
4. Deploy the repository's `firestore.rules` and `firestore.indexes.json`. On your computer, from the repository root:

```bash
npm --prefix rules-test ci
./rules-test/node_modules/.bin/firebase login
./rules-test/node_modules/.bin/firebase deploy --project reading-1eb24 --only firestore:rules,firestore:indexes
```

In Windows Git Bash the same commands work. Alternatively paste `firestore.rules` into Firestore → Rules and publish. Add a collection-scope composite index for collection `submissions`, fields `teacherId` Ascending and `status` Ascending. Wait until it is ready. Do not select test mode or permissive rules to bypass an error.

5. With the signup update installed, users choose **Create an account** and enter a name, email, password (at least 8 characters), confirmation, and Student or Teacher account type. Firebase Authentication creates the login; Firestore creates the matching `users/<UID>` profile automatically. Existing manually provisioned accounts still work.

The account type is chosen once and cannot be changed in the app. Both teacher and student registration are open by design; a teacher label is self-selected, not verified proof of school employment. A new teacher only manages their own classes/materials/results and cannot read another teacher's roster. Joining a class as a student still requires the owning teacher's approval. Administrator roles and extra profile fields cannot be self-created.

If Auth creation succeeds but Firestore setup fails, the form changes to **Finish your profile**. Retry profile setup without creating a second Auth account. Signing in again or reopening the app also resumes missing-profile setup. Returning to sign-in cancels setup and signs out. Existing profiles are never overwritten by this recovery flow.

Manual console provisioning remains an alternative: create an Auth account, copy its UID, then create `users/<UID>` with only `displayName` (string) and `role` (`student` or `teacher`). Never share passwords or administrator/service-account credentials in chat or source code.

6. Download the CI artifact **reading-circle-spark-apk** (not the demo artifact). It embeds the uploaded Android app configuration for `reading-1eb24`. No live account is contacted during compilation. A successful build does not prove the console provider, rules, index, or accounts are configured.

Local build alternative:

```bash
bash tool/bootstrap.sh
flutter run --dart-define-from-file=config/reading-1eb24.json
```

There is no requirement to install the Google Services Gradle plugin: the app initializes Firebase with explicit FirebaseOptions. The Android package is `edu.readingcircle.reading_practice`.

## Free-tier grading and result delivery

A student sends **immutable answers** to `submissions/<assignmentId>` with a server timestamp. The student sees **Awaiting grading**, not a provisional score. Correct keys are never readable by students, including after grading. Students cannot write attempts/results or modify/repeat a submitted answer set.

Opening or refreshing the signed-in teacher workspace grades up to 100 pending submissions using that teacher's private answer keys. One Firestore transaction creates the result and marks the submission graded. Refresh again if more than 100 are waiting. Multiple teacher devices/retries cannot overwrite a result. Students then refresh to see their scores and explanations. **The teacher must open/refresh the app; no background server runs.** Demo mode retains immediate in-memory grading.

Teachers are trusted graders and publishers. A modified teacher client can write different scores for its own assigned students; results are not independent server attestations. This design is for teacher-led practice, not high-stakes examinations. Suggestions remain teacher-reviewed and use graded results only.

## Other authorization boundaries

- Teachers create immutable material and key documents together. Keys stay teacher-only.
- Joining codes are eight random characters. Registered users may look up a known code; listing codes is denied. A code lookup reveals only class/teacher IDs, not a roster.
- Students create a request using their registered display name; the owning teacher approves one requested student at a time. Class size is at most 100.
- Assignments require teacher ownership, approved enrollment, an exact published material snapshot, and an optional future due date within 366 days. Deterministic IDs prevent reassignment of the same passage in the same class to the same student.
- Class rosters and materials are teacher-only. Students read only their assigned snapshots, their own submissions, and their own graded results.
- No role changes after registration, student-written scores, automatic difficulty advancement, audio recordings, file uploads, or paid AI service is used.

## Device verification after deployment

Teacher signs in → creates a class and a passage → shares the code. Student signs in → requests membership. Teacher refreshes → approves → assigns. Student refreshes → reads → submits → sees Awaiting grading. Teacher refreshes → grades and sees progress. Student refreshes → sees result and explanations. Restart both apps and confirm the records persist. Also test password reset delivery.

Only SDK caching is present. Submissions require an online transaction and are confirmed only after it completes. Selected quiz answers can be restored from a confirmed local save on the same device/account. Retry a failed submission; an accepted prior answer set is preserved. No reliable offline queue or automatic background grading is implemented.

## Legacy backend

`functions/` is retained as historical source only. It is absent from `firebase.json`, unused by the Flutter app, and not deployed or invoked by active workflows. Do not deploy it for this Spark project. Old Functions-era attempts/classes are not migrated by this milestone; start with a fresh development database.

## Sources

- https://firebase.google.com/docs/projects/billing/firebase-pricing-plans
- https://firebase.google.com/docs/firestore/quotas
- https://firebase.google.com/docs/firestore/security/rules-conditions
- https://firebase.google.com/docs/projects/learn-more#config-files-objects

## Deploying the signup update

Review/merge the signup PR and pull its code before deploying. On Windows Command Prompt, from the repository root, run this single command after the earlier npm install/login:

```cmd
rules-test\node_modules\.bin\firebase.cmd deploy --project reading-1eb24 --only firestore:rules
```

Install the new `reading-circle-spark-apk` afterward. Old rules block profile creation; the new APK alone does not deploy rules. Existing role fields remain immutable; account owners may edit their display name. No new indexes, paid service, verification email flow, teacher approval queue, or Cloud Functions are added by signup. Firebase's configured password policy may be stricter than the form's eight-character minimum. Test a fresh teacher and student signup, sign-out/sign-in, duplicate email, and interrupted profile setup on real devices.

## Account settings rules update

The Account screen permits editing only the signed-in user’s display name. Deploy the latest rules before using this feature. Roles, other accounts and extra fields remain protected. Historical class rosters keep the names saved at enrollment. See [account and logout setup](ACCOUNT.md).

## Local recovery update

Reading/quiz/material drafts use app-private local files, not extra Firestore collections. No new rule/index or billing-dependent service is required. Drafts are scoped to project/account and do not synchronize across devices; see [recovery behavior](RECOVERY.md).
