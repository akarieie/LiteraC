# Reading and draft recovery

This milestone saves local work on the Android device. It does not add an offline submission queue, offline grading, or cross-device draft synchronization.

## Students

Reading saves the scroll offset and text size. Reopening the same assignment restores those settings, clamping the offset to the available page length. Position changes are debounced by 200 ms, and leaving/backgrounding also requests a save. A change still in flight can be lost if the process is killed before it is committed.

Selecting a quiz option immediately requests a local save. The draft contains the answer indices and a stable submission ID; it contains no answer key or final score. Reopening restores the answers only if the passage/question fingerprint matches. A failed online send keeps the draft and submission ID. Confirmed receipt (including Awaiting grading) clears the quiz draft; backend assignment idempotency continues to prevent extra scored attempts. Saving a draft never submits it.

Home/Reading can mark saved work In progress and Resume available. Completed and submitted states still come from server records. Only previously cached cloud passages may be available offline; local progress alone is not a downloaded passage library.

## Teachers

Materials → Saved drafts lists unpublished materials for the current account. Create material autosaves edits after 350 ms; Save draft explicitly saves incomplete work. Titles, passage, grade/difficulty, vocabulary, questions/options/skill tags, correct options and explanations are retained. Reopening a draft restores all fields. A confirmed publication removes its local draft; failed publication keeps local work. Draft deletion asks for confirmation and never deletes a published material. An unreadable saved material is not overwritten by an empty editor.

A draft update still in flight can be lost on abrupt process termination. Publication still requires connectivity and teacher authorization; do not treat a local draft as published. If publication succeeded but local cleanup fails, an old draft may remain—check the published library before publishing it again.

## Isolation and storage

Firebase drafts are namespaced by project ID and Auth UID, and each screen captures its namespace when opened. Demo drafts use a separate in-memory namespace and reset on restart. Student assignments use their exact assignment ID and a passage/question fingerprint. Teachers cannot see another account's local drafts through the app.

Connected builds write JSON files under the app's Application Support directory. Writes are serialized, flushed and renamed; incomplete temporary files are ignored. Content is snapshotted before entering the write queue to prevent later controller edits from changing an earlier save. Hashed paths provide safe namespacing, not encryption. Local files do not contain account passwords. Android manifest backup flags are disabled for the app. Account isolation is an app boundary, not protection against an unlocked/rooted device.

Uninstalling, clearing app data, switching devices, or losing the device removes access to these local copies. No cloud recovery is promised. Read/write failures show a restore/save warning rather than a false saved state. Corrupt committed files are not silently deleted.

## Verification

Automated tests cover real filesystem reopening, account/project/kind isolation, ordered writes/deletion, interrupted temporary files, malformed records, recovery after I/O failure, question fingerprint checks, and widget restoration/failed send/receipt cleanup/material publishing.

After installing the connected APK, use fictitious accounts: read and change text size → wait for saved status → close/reopen → resume. Answer part of a quiz → wait for saved status → reopen → verify answers. Switch accounts and confirm no draft leaks. Save a partial teacher material, reopen it, then publish while online. Test a failed send and retry without a second result. Physical-device persistence and actual interrupted-process behavior still require this check.
