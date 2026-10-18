# GitHub Actions setup

## Repository setup

Create an empty GitHub repository, then push the **contents of this project folder** so `pubspec.yaml` and `.github/` are at the repository root. Commit `pubspec.lock` and both npm lockfiles. Do not commit credentials or signing files.

```bash
git init -b main
git add .
git commit -m "Start Grades 7–10 reading app and CI workflows"
git remote add origin YOUR_REPOSITORY_GIT_URL
git push -u origin main
```

Enable branch protection requiring the `flutter` and `rules` checks. Keep working changes on feature branches and merge through pull requests.

## Continuous integration

`ci.yml` runs on PRs, pushes to main/develop, and manual dispatch:

1. Flutter 3.38.5, Dart format, static analysis and Flutter tests.
2. Client-SDK Firestore Security Rules and workflow integration tests against the local emulator (`demo-reading-circle`), including teacher grading.
3. Demo and Spark-connected debug APKs attached to the successful Flutter job for 14 days. The demo artifact is sample-data mode. `reading-circle-spark-apk` connects to `reading-1eb24` after console setup. Neither debug artifact is a production release. Download it from the workflow's Artifacts section.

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

`deliver-pilot.yml` provides a manually triggered pipeline that validates, builds, deploys Firestore rules/indexes only, then distributes the signed APK through Firebase App Distribution. It additionally needs environment secrets:

| Secret | Value |
| --- | --- |
| FIREBASE_SERVICE_ACCOUNT_JSON | Service account credentials authorized to deploy the selected project's Firestore rules/indexes and distribute builds |
| FIREBASE_TESTER_GROUPS | Existing Firebase App Distribution group aliases, comma separated |

Use a dedicated pilot project. Configure tester groups and project permissions in Firebase before running delivery. All actions use the selected branch; review its rules changes before approving the `pilot` environment. Do not use the production school project for an initial trial.

Deployment credentials need project-specific IAM permissions; follow Firebase's documentation and your school's access policy. The workflow uses Application Default Credentials. Never paste service account keys into source code or workflow YAML.

## References

- https://docs.flutter.dev/deployment/cd
- https://github.com/subosito/flutter-action
- https://docs.github.com/en/actions/tutorials/store-and-share-data
- https://firebase.google.com/docs/app-distribution/android/distribute-cli
- https://firebase.google.com/docs/cli#cli-ci-systems

## Spark billing boundary

Active deployment workflows use `--only firestore:rules,firestore:indexes`. Cloud Functions are not installed, tested, or deployed by these workflows. No cloud deployment runs on a pull request. The optional signed delivery workflow still needs administrator credentials and signing secrets; use the connected debug artifact for the initial two-device test. If branch protection requires the old `backend` check, remove that obsolete requirement; keep `flutter` and `rules`.
