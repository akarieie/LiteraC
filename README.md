# Mobile-App — Reading Circle (Grades 7–10)

Flutter Android starter with student and teacher experiences, sample-data mode, Firebase backend, tests, and GitHub Actions. **This is the first implementation milestone, not the complete specification.** Working title: Reading Circle.

## Run the sample-data app

Install **Flutter 3.38.5** and Android tooling. From this folder:

```bash
bash tool/bootstrap.sh
flutter run --dart-define=DEMO_MODE=true
```

The login form works with explicit sample credentials. Choose **Fill student account**, then **Sign in**. Open the assigned garden passage, answer its five questions, and review explanations. Sign out, choose **Fill teacher account**, then **Sign in**, and open **Students** to see the result. The same in-memory repository survives role switching. Restarting the app clears sample data. Sample passage and questions are original demonstration content, not a validated assessment.

The first milestone uses **one Android app with two account roles**. Separate store apps or role-specific application IDs are not yet implemented. In Firebase mode, role comes from the school-provisioned user document; users cannot choose or change it in the app.

## Included

- Student reading screen, adjustable text size, vocabulary notes, quizzes and result history.
- Teacher class creation, joining codes, enrollment approval, material authoring for Grades 7–10, assignment and individual results.
- Published material records are immutable; create another material to revise content.
- Firebase Authentication, server-side grading, ownership checks, transactions to prevent duplicate attempts, and client-write restrictions.
- GitHub Actions analysis, tests, demo APK upload, and a separate signed pilot build.

## Not yet implemented

Automatic material recommendations (the teacher screen explains the evidence requirement), saved drafts/bookmarks, reliable offline submission queue, teacher feedback notes, due dates, retakes, charts, and separate student/teacher APKs. Material editor currently uses English and an introductory difficulty label. Teachers can select Grades 7–10, but the sample passage is Grade 7 only. All classroom materials need teacher review.

## Validate

```bash
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test --coverage
npm --prefix functions ci
npm --prefix functions test
npm --prefix rules-test ci
./rules-test/node_modules/.bin/firebase emulators:exec --only firestore --project demo-reading-circle 'cd rules-test && npm test && cd .. && node --test functions/test/integration.cjs'
```

See [Firebase setup](docs/FIREBASE.md), [CI/CD setup](docs/CI_CD.md), and [implementation status](docs/STATUS.md).

## Project layout

- `lib/`: Flutter screens, domain types, memory and Firebase repositories.
- `functions/`: TypeScript callable endpoints, grading and unit tests.
- `firestore.rules`: all client writes denied; selected reads by ownership.
- `rules-test/`: Firestore emulator access tests.
- `tool/`: Android scaffold and release configuration scripts.
- `.github/workflows/`: automated checks and signed pilot build.

Android platform files are generated from the pinned Flutter template by `tool/bootstrap.sh`. Custom Android changes live in `tool/configure_android.py`; update it before regenerating. Do not run `flutter create .` over this starter, because it may add an unrelated default test.

No cloud project, repository remote, credentials, or deployments are created by the starter.

## Screens

Actual Flutter test renders are in `docs/previews/` (login, student home, reading screen, teacher overview).

## Start with CI only

You can push this source to GitHub without installing Flutter locally: the workflow installs Flutter and generates the Android scaffold. On Windows, the git commands can be run in Git Bash. Local `tool/bootstrap.sh` requires Bash and Python 3 as well as Flutter.


## Login milestone

- Email/password form with validation, password visibility, keyboard actions, autofill hints, loading, and friendly errors.
- Student and teacher routing uses the authenticated account role. Existing sessions are checked when the login screen starts; signing out clears the password field.
- Sample accounts: `student@readingcircle.demo` and `teacher@readingcircle.demo`, both with password `ReadDemo123!`. These are public demo credentials only; they do not sign in to a school Firebase project.
- Forgot-password screen calls Firebase in connected mode. Demo mode clearly disables email sending. Real authentication, session persistence, and reset-email delivery still require Firebase configuration and device testing.

See [login behavior and test plan](docs/LOGIN.md).
