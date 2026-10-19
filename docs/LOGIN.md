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
- Layout scrolls for small screens and the keyboard. Self-registration is included for connected accounts. Google login and custom remember-me storage are not included.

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

## Student and teacher signup

Create an account opens a name/email/password/confirmation form and Student/Teacher selection. Names must be nonblank and up to 80 characters; passwords must be at least eight characters and match confirmation. Firebase may enforce a stricter configured password policy. Loading prevents duplicate submits and back navigation during a request. Demo mode disables creation.

Firebase creates the Auth user first, then a transaction creates `users/<UID>` only if absent. Rules allow exactly `displayName` and either `student` or `teacher` for the authenticated user's own new profile. Only own display-name updates are allowed; role changes, deletion, other-user writes, administrator roles and listing profiles remain denied. Teacher signup is open, not a school-identity verification process; ownership checks still restrict each teacher to their own records.

If the Auth account is created but its profile is missing, retry the form's Finish setup action. Sign-in and session restoration also detect this state and open profile completion; canceling signs out. Existing role profiles are reused, never replaced. No email verification or teacher-approval gate is introduced.

Automated signup tests cover both role routes, field validation, duplicate email, interrupted-profile recovery/restart/sign-in, cancel/sign-out, pending submit protection and demo restrictions. Emulator tests exercise self-profile creation and immutable roles plus new-teacher ownership. Live Auth account creation still needs a physical-device check after deploying the updated rules.

## Explicit logout

Closing a child route no longer signs out. Dashboard system Back is guarded; only the confirmed Log out action signs out and returns to login. The header opens My account for display-name editing and password-reset email requests. See [account behavior](ACCOUNT.md).
