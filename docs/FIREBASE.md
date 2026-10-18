# Firebase setup — Android

1. Create/select your development Firebase project and register an Android app with package `edu.readingcircle.reading_practice`.
2. Enable Email/Password authentication and create a Firestore database. Cloud Functions deployment requires a project/billing configuration that supports it; check the Firebase console before deployment. Use a separate pilot project for real records.
3. Create teacher and student Auth accounts through the Firebase console. Using trusted administrator access, create `users/<Auth UID>` with `displayName` (string) and `role` (`teacher` or `student`). Do not allow client writes to this collection.
4. Install dependencies and deploy only to your selected project:

```bash
npm --prefix functions ci
npm --prefix rules-test ci
./rules-test/node_modules/.bin/firebase login
./rules-test/node_modules/.bin/firebase deploy --project YOUR_PROJECT_ID --only functions,firestore:rules,firestore:indexes
```

5. Obtain the Android Firebase application configuration from project settings. Create a local **git-ignored** file `.env.pilot.json`:

```json
{
  "FIREBASE_API_KEY": "your-android-api-key",
  "FIREBASE_APP_ID": "your-android-app-id",
  "FIREBASE_SENDER_ID": "your-messaging-sender-id",
  "FIREBASE_PROJECT_ID": "your-project-id"
}
```

6. Run:

```bash
bash tool/bootstrap.sh
flutter run --dart-define=DEMO_MODE=false --dart-define-from-file=.env.pilot.json
```

The app uses explicit FirebaseOptions, so this starter does not require `google-services.json` or generated `firebase_options.dart`. Sign in as teacher, create a class, publish a material, and share the joining code. Sign in as student and request access. Teacher approves the request and assigns a passage. Student submits; the server validates membership and grades. Teacher refreshes Students to view results.

## Server contract

Callable functions are in the default `us-central1` region. Endpoints: `createClass`, `requestJoin`, `approveJoin`, `publishMaterial`, `assignMaterial`, `submitQuiz`. A pilot class is limited to 100 students; materials to 10 questions with three options each. Submission results are stored once per student assignment. Retrying returns the stored result without overwriting it.

Materials and keys are stored separately. Students receive safe material snapshots in their assignments. Correct keys never come from the client. Explanations are returned with a graded submission. Authentication is required and each endpoint validates the provisioned role. Firestore Rules protect direct client reads/writes; Admin SDK endpoints separately enforce authorization.

Approval stores the student display name in the teacher-owned class roster. Older classes without a stored name fall back to the student ID. Class documents remain unreadable to students and unrelated teachers. No recordings are collected.

## Offline behavior

Only SDK caching is present. Do not rely on offline grading or background sync. Quiz answers remain on the quiz screen only and are lost if the screen/app closes. A failed submission has no confirmed score until retried successfully. The backend prevents a duplicate result even if the student opens the quiz again.

## References

- https://firebase.google.com/docs/flutter/setup
- https://firebase.google.com/docs/functions/callable
- https://firebase.google.com/docs/firestore/security/overview
- https://firebase.google.com/docs/projects/api-keys


## Login and password reset

The login form is available in both modes. Connected builds accept only school-provisioned Firebase email/password accounts. A valid school profile determines the workspace; no client role picker grants teacher permissions. Startup waits for the Auth SDK's initial session state and verifies the school profile before routing.

Forgot password requests `sendPasswordResetEmail` and shows a neutral confirmation. Configure your Firebase Authentication email templates, authorized domains, and email/password provider before testing delivery. Reset emails and real credential verification have not been exercised against your project. The app does not create student or teacher accounts.


## Core assignment and material fields

`publishMaterial` accepts optional vocabulary as a word-to-meaning map, with up to 20 entries (words up to 80 characters; meanings up to 500). Keys and explanations remain separate from student-visible material snapshots.

`assignMaterial` optionally accepts `studentId` and `dueAtMs`. The selected student must be enrolled in the teacher-owned class; the material must also belong to the teacher. Due dates must be future integer timestamps within 366 days. Omit `studentId` for the whole class. Assignment IDs are deterministic per class/material/student; transactions skip existing recipients and reject a request when every selected recipient already has the assignment. Existing assignments are not silently edited by a repeated call. Overdue status is informational and does not prevent quiz submission.

Recommendation rules run in the teacher UI against permitted, server-graded records. A suggestion itself writes nothing. Reviewing and confirming it calls the same authorized assignment endpoint. No AI service is used.
