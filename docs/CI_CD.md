# GitHub Actions setup

## Repository setup

Repository: https://github.com/akarieie/Mobile-App. The project files belong at the repository root, with `pubspec.yaml` and `.github/` alongside each other. Flutter and npm lockfiles are committed. Credentials and signing files must remain outside version control.

Create a feature branch for changes and open a pull request to main. The initial starter pull request runs checks and builds a demo APK without Firebase secrets.

Enable branch protection requiring the `flutter`, `backend`, and `rules` checks. Keep working changes on feature branches and merge through pull requests.

## Continuous integration

`ci.yml` runs on PRs, pushes to main/develop, and manual dispatch:

1. Flutter 3.38.5, Dart format, static analysis and Flutter tests.
2. TypeScript build and grading tests on Node 22.
3. Firestore Rules tests and direct callable-handler integration tests against the local Firestore emulator, using a demo project. The latter exercise backend logic without HTTP transport.
4. Demo debug APK attached to the successful Flutter job for 14 days. This artifact is sample-data mode and is not a production release. Download it from the workflow's Artifacts section.

The platform scaffold is generated with a fixed Flutter version. Third-party actions use version tags; consider pinning reviewed action commit SHAs under your repository policy.

## Signed pilot build

Create a GitHub environment named `pilot`; add required reviewers if you want a deployment approval gate. Add these **environment secrets**:

| Secret | Value |
| --- | --- |
| FIREBASE_ANDROID_DART_DEFINES_JSON | Complete four-field JSON described in FIREBASE.md; no DEMO_MODE key |
| ANDROID_KEYSTORE_BASE64 | Base64 of your upload keystore |
| ANDROID_STORE_PASSWORD | Keystore password |
| ANDROID_KEY_PASSWORD | Key password |
| ANDROID_KEY_ALIAS | Keystore alias |

Keep a secure backup of the signing key. Update the example Android package ID before first real distribution if your school requires another ID.

Run **Signed pilot build** through Actions → Run workflow on a reviewed branch. It reruns formatting, analysis, tests and emulator checks before building a Firebase-connected release APK. Build number uses the workflow run number. The APK is uploaded as a private workflow artifact where repository access permits. The workflow does **not** publish to Google Play or deploy the backend.

## Continuous delivery to pilot testers

`deliver-pilot.yml` provides a manually triggered pipeline that validates, builds, deploys backend/rules, then distributes the signed APK through Firebase App Distribution. It additionally needs environment secrets:

| Secret | Value |
| --- | --- |
| FIREBASE_SERVICE_ACCOUNT_JSON | Service account credentials authorized to deploy the selected project's functions/rules and distribute builds |
| FIREBASE_TESTER_GROUPS | Existing Firebase App Distribution group aliases, comma separated |

Use a dedicated pilot project. Configure tester groups and project permissions in Firebase before running delivery. All actions use the selected branch; review its backend and rules changes before approving the `pilot` environment. Do not use the production school project for an initial trial.

Deployment credentials need project-specific IAM permissions; follow Firebase's documentation and your school's access policy. The workflow uses Application Default Credentials. Never paste service account keys into source code or workflow YAML.

## References

- https://docs.flutter.dev/deployment/cd
- https://github.com/subosito/flutter-action
- https://docs.github.com/en/actions/tutorials/store-and-share-data
- https://firebase.google.com/docs/app-distribution/android/distribute-cli
- https://firebase.google.com/docs/cli#cli-ci-systems
