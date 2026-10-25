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

Keep working changes on feature branches and merge through pull requests. Checks now run manually. If branch protection requires automatically posted checks, review that setting: a PR will not generate `flutter` or `rules` checks by itself. Run checks deliberately on the reviewed branch before merging.

## Manual checks and APK builds

To conserve the free Actions allowance, `ci.yml` uses only `workflow_dispatch`. Pushes and pull requests do not start it automatically.

After this workflow change is merged into the default branch:

1. Open **Actions → Manual checks and APK → Run workflow**.
2. Select the reviewed branch.
3. Choose `firebase` (default) for the connected APK, `demo` for sample data, or `checks` for validation without an APK.
4. Click **Run workflow**. Each run first checks Firestore rules, then Dart formatting, analysis and the complete Flutter test suite.
5. Download `literac-firebase-apk` or `literac-demo-apk` from the run's Artifacts section within **one day**. Each build produces only the selected debug APK; neither is a production release.

Routine runs no longer render screenshots or upload screenshots, coverage or lockfile artifacts. Failed checks prevent building. Existing cancellation of an older run on the same branch is retained. No workflow was dispatched to validate this configuration change, to avoid consuming the exhausted allowance.

The platform scaffold is generated with Flutter 3.38.5. Third-party actions use version tags; consider pinning reviewed action commit SHAs under your repository policy.

### Freeing artifact storage

Download any APK you need to keep first. Open **Actions**, select an old completed run, scroll to **Artifacts**, and click the trash icon beside each unwanted artifact. Start with old APKs. Artifact deletion is permanent; it does not delete source code or commits.

One-day retention applies to new uploads; it does not retroactively remove older artifacts. Deleting artifacts frees storage but does not restore consumed runner minutes. GitHub minutes reset with the billing cycle. The previous upload error stated quota usage is recalculated every 6–12 hours, so an immediate retry may still fail.

Official instructions:
- https://docs.github.com/en/actions/how-tos/manage-workflow-runs/remove-workflow-artifacts
- https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow
- https://docs.github.com/en/billing/concepts/product-billing/github-actions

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

Active deployment workflows use `--only firestore:rules,firestore:indexes`. Cloud Functions are not installed, tested, or deployed by these workflows. No cloud deployment runs on a pull request. The optional signed delivery workflow still needs administrator credentials and signing secrets; use the connected debug artifact for the initial two-device test. If branch protection requires the old `backend` check, remove that obsolete requirement; review the `flutter` and `rules` requirements for the manual workflow.
