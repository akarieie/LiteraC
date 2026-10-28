# Submission queue

Implemented in the feature branch; phone acceptance remains pending. The approved design is in docs/superpowers/specs/2026-10-27-submission-outbox-design.md.

Students explicitly submit completed answers. The app must commit an immutable local record before confirming Waiting to send. The workspace retries while open and offers Sync now. Closing the app pauses sending; reopening the same account resumes it. Sync now also refreshes accepted receipts for later grading feedback; a failed refresh keeps the previous receipt. Signing out retains local work but stops sending. Uninstalling/clearing app data can erase unsent answers.

Awaiting grading means the server accepted the answers; a teacher still needs to open/refresh their workspace. Needs attention preserves answers when access, content or an existing conflicting submission blocks sending. Check again revalidates blocked work. An authentication block retries once in a newly opened account session or through Sync now; permission/content/conflict blocks require Check again. Device completion times are not trusted server timestamps. Due dates remain advisory under existing rules.

## Phone acceptance (not yet verified)
1. Download an assignment, go offline, answer all questions, and Submit. Check Waiting to send.
2. Restart in airplane mode; open Saved work → Submissions and review locked answers.
3. Remove the activity download and confirm the queue entry still opens its passage/questions.
4. Reconnect with the app open. Confirm server receipt, then teacher refresh/grading and student refresh.
5. Repeat Sync now and confirm one server submission/result.
6. Queue another item, sign out, sign in to another account and check isolation. Return to original account.
7. Submit different answers from a second device; verify conflict preserves this device's copy without replacing server answers.
8. Test interrupted sends, low storage and background/resume. Do not uninstall with unsent work.
