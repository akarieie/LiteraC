# LiteraC

Recording infrastructure is prepared separately from the upcoming recording UI. See [private audio setup, quotas and retention](docs/RECORDINGS.md) for the required Supabase deployment, Firebase claim provisioning and live checks. Builds remain manual.

Flutter Android starter with student and teacher experiences, sample-data mode, Firebase backend, tests, and GitHub Actions. **This implements the login and core reading workflows, not the complete specification.** App name: LiteraC.

## Run the sample-data app

Install **Flutter 3.38.5** and Android tooling. From this folder:

```bash
bash tool/bootstrap.sh
flutter run --dart-define=DEMO_MODE=true
```

The login form works with explicit sample credentials. Choose **Fill student account**, then **Sign in**. Open the assigned garden passage, answer its five questions, and review explanations. Sign out, choose **Fill teacher account**, then **Sign in**, and open **Students** to see the result. The same in-memory repository survives role switching. Restarting the app clears sample data. Sample passage and questions are original demonstration content, not a validated assessment.

The first milestone uses **one Android app with two account roles**. Separate store apps or role-specific application IDs are not yet implemented. In Firebase mode, users can register as Student or Teacher. Their initial role is stored in their own user profile with an immutable role; it cannot be changed in the app. Teachers only manage their own classes.

## Included

- Student reading screen, adjustable text size, vocabulary notes, quizzes and result history.
- Teacher class creation, joining codes, enrollment approval, material authoring for Grades 7–10, assignment and individual results.
- Published material records are immutable; create another material to revise content.
- Firebase Spark Authentication and Firestore, teacher-device grading, ownership rules, immutable submissions and transactions to prevent duplicate results. Connected students wait for their teacher to open/refresh the app before seeing a score.
- GitHub Actions analysis, tests, demo APK upload, and a separate signed pilot build.

## Not yet implemented

A reliable offline submission queue, private teacher notes, bookmarks, retakes, standardized baseline/follow-up assessment, richer charts, and separate student/teacher APKs remain future work. Local reading/quiz recovery and saved teacher material drafts are implemented; see docs/RECOVERY.md. Materials currently use English and teacher-selected difficulty tags. Sample materials cover Grades 7–10, but their grade tags are illustrative rather than validated assessment levels. All classroom materials need teacher review.

## Validate

```bash
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test --coverage
npm --prefix rules-test ci
./rules-test/node_modules/.bin/firebase emulators:exec --only firestore --project demo-reading-circle 'cd rules-test && npm test'
```

See [Firebase setup](docs/FIREBASE.md), [CI/CD setup](docs/CI_CD.md), and [implementation status](docs/STATUS.md).

## Project layout

- `lib/`: Flutter screens, domain types, memory and Firebase repositories.
- `functions/`: historical Functions backend; unused and excluded from deployment in the Spark version.
- `firestore.rules`: validated student submissions and teacher-only authoring, enrollment, assignment and grading.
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


## Core workflows

- Material preview, question preview, optional vocabulary notes, grade and difficulty filters.
- Teacher assignments for a whole class or one enrolled student, with optional due dates. Firestore Security Rules enforce membership/ownership; immutable deterministic assignment IDs prevent duplicates.
- Student To do / Overdue / Completed task filters and score history. Overdue tasks remain available.
- Named student rosters and recent skill evidence grouped by grade, language and teacher-selected difficulty.
- Rule-based suggested practice from the latest three distinct-passage first attempts, with at least five answered questions for a skill. Suggestions exclude existing assignments and completed materials. Teachers review and explicitly confirm; the app does not diagnose or automatically increase difficulty.

See [core feature test guide](docs/CORE_FEATURES.md). CI attaches actual sample-only renders as `core-screen-previews` and the current demo APK as `reading-circle-demo-apk`.

## Spark connected build

Use CI artifact **reading-circle-spark-apk** for `reading-1eb24`. The app configuration is included; the project owner must enable email/password login, create the database and deploy rules/indexes first; users can then register in the app. See [setup and teacher-device grading](docs/FIREBASE.md). Keep the project on Spark without a linked billing account. A student submission waits for the teacher to open/refresh the workspace; refresh the student app afterward to see the result. The demo artifact still uses sample accounts and immediate in-memory grading.

## Self-registration

Connected users can choose **Create an account** on the login screen. Enter a name, email, password and confirmation, then choose Student or Teacher. Profile setup resumes after an interrupted signup; existing profiles/roles cannot be overwritten. Demo mode shows the form but disables real account creation. Deploy the signup rules before installing the updated APK; see [Firebase setup](docs/FIREBASE.md).

## Account and dashboard update

The workspace has a shared visual theme, an Account screen with name editing/email/password-reset controls, and confirmed Log out actions. Dashboard Back navigation never signs out. Deploy the updated rules to enable profile name editing. See [account behavior and device checks](docs/ACCOUNT.md).

## Saved local work

Reading position/text size, selected quiz answers with a stable submission ID, and unpublished teacher material drafts can be restored on the same device and account. Demo copies are memory-only. Local saving does not queue a submission or produce a score. See [recovery behavior and device tests](docs/RECOVERY.md).

Read-aloud recording, additive migration, private teacher review and owner-run native/hosted acceptance: [docs/READ_ALOUD.md](docs/READ_ALOUD.md). On Windows Git Bash where `python3` opens the Microsoft Store, use the documented `python3(){ py "$@"; }; export -f python3` workaround before bootstrap.
