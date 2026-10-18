# Login milestone

## Try without Firebase

Use the demo APK from this pull request's successful Actions run. Choose Fill student account or Fill teacher account, then Sign in. You can also type:

| Role | Sample email | Sample password |
| --- | --- | --- |
| Student | student@readingcircle.demo | ReadDemo123! |
| Teacher | teacher@readingcircle.demo | ReadDemo123! |

These credentials only select known sample accounts in memory. An unknown email or wrong password shows an error. This does not validate a real school account. The sample buttons are absent in Firebase-connected builds.

## Behavior

- Required email/password fields; basic email shape validation before sending a request. Login does not impose a new minimum password length on existing accounts.
- Email whitespace is trimmed; password text is preserved as entered.
- Password visibility toggle, keyboard next/done actions, username/password autofill hints, and screen-reader error announcements.
- Controls disabled during requests. Duplicate taps do not submit another sign-in request.
- Friendly credential, connection, throttling, account-disabled, and school-profile errors. Provider exception text is not shown.
- Successful sign-in uses the account role to open the student or teacher workspace. The startup session check also verifies the school profile. Sign-out clears the password field and re-hides it.
- Forgot-password flow validates email, handles errors, and shows a neutral confirmation. In demo mode it explicitly says no reset emails are sent and disables the send button.
- Layout scrolls for small screens and the keyboard. No self-registration, Google login, or custom remember-me storage is included.

## Validation

Automated tests cover invalid credentials, form validation, password visibility, demo account filling, teacher routing and sign-out, pending request protection, network failures, session restoration, disabled demo reset, reset validation/confirmation, and reset error recovery. The reading-to-quiz flow continues to run.

Real Firebase authentication, provider-side session persistence, autofill on a physical device, and actual reset-email delivery require a configured project and device tests. The local tests use a fake repository for connected-mode UI; they send no emails.

## Manual device checks

1. Submit blank fields and an invalid email; verify field errors.
2. Use a sample account with the wrong password; verify safe error and retry.
3. Fill a sample student, toggle password visibility, and sign in.
4. Sign out; verify the password field is empty. Fill the teacher account and verify teacher workspace.
5. Open Forgot password; confirm the demo warning and disabled send action.
6. With Firebase configured, test valid/invalid school accounts, poor connectivity, reopening a signed-in app, signing out, and receiving a reset email. Confirm neither role can choose or promote its own permissions.
