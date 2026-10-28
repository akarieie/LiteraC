# Read-aloud recording and teacher review

Status: proposed implementation design, pending user review. The user approved teacher-selected read-aloud activities and the student recording/attempt-history/teacher-review direction. This document makes the remaining behavior concrete before implementation.

## Purpose and existing foundation

LiteraC serves Grades 7–10. Add passage recording so an assigned teacher can hear the student's reading and see the recorded take history. Retain the simpler UI, Firebase Spark, Supabase Free, and manual-only GitHub builds. The merged upload foundation provides Firebase-token checks, Firestore ownership checks, bounded private AAC-LC uploads, quota accounting and 30-day retention. It currently allows one immutable final file per assignment and has no microphone, take ledger or audio queue UI.

Take history is evidence of sessions observed by LiteraC, not proof that a student read independently or never practised/recorded outside the app. No speech recognition, AI grading, automatic fluency score, background microphone capture or public audio URLs.

## Approaches and decisions

The user accepted the recommended teacher-selected approach: a teacher enables **Read aloud** when assigning a passage. Requiring audio for every passage was the alternative; it would impose recording on existing quiz-only work. Existing assignments and new assignments without the switch keep their current behavior. Published assignments remain immutable; an existing assignment is not silently converted into an audio assessment.

Extend the existing private server gateway for take authorization/history, final audio, feedback and teacher-approved retries. Client-only counters could be reset or miss interruptions, so assessed starts are server-issued. Keep offline practice explicitly labelled unverified. No second login, privileged key in the app, new paid service or Firebase Functions deployment. The local administrator claim command remains required for newly registered recording users in this milestone.

## Teacher assignment controls

The assignment dialog gets one **Read aloud** switch, off by default. When enabled it reveals **Practice** or **Assessed** mode; assessed is the proposed default. Practice permits three takes; assessed permits one unless the teacher grants another. These defaults follow the earlier project direction and are restated here for approval. The passage and quiz remain the same content.

Use an optional immutable `readAloudMode` assignment field with values `practice` or `assessed`. Missing means quiz-only. Update Firebase assignment validation, repository/model serializers, downloads and demo data together. Older saved downloads remain readable; a refreshed download brings the mode. Do not rewrite old assignments or make extra microphone prompts for quiz-only activities.

## Student experience

Reading remains on screen while recording. Put a compact recording panel below the title with one primary control: **Start recording**, then **Stop**, then **Submit recording**. Secondary actions (listen, discard, take history) are grouped under Details/options. Show a short timer, take count and clear local/sending/received/error state. Show a concise notice that the assigned teacher can listen and that audio expires 30 days after receipt. Request microphone permission only after Start; explain denied permission and leave the passage usable.

Record mono AAC-LC at 16 kHz and target 32 kbps into an app-private M4A file. Stop at 179 seconds to leave encoder-padding margin below the server's 180-second timeline ceiling; independently enforce the 2,000,000-byte cap. No pause/resume within a take: stopping, leaving the app, losing audio focus, screen lock, logout or interruption ends that take. Do not record in the background. A usable interrupted file remains recoverable and labelled Interrupted. If no usable file remains, retain the session record and show that no recording was saved.

For an assessed take, permission is checked first; a server-issued start authorization and durable local session record must succeed before capture begins. An authorization that succeeds but loses its response is reconciled using the same request UUID, not retried as another take. A recorder failure after authorization still appears in the history, explaining why the permitted session was used. Assessed capture can continue if connectivity drops after an authorized start, and its saved file can upload later. A new assessed take cannot start fully offline.

Practice can start offline from a complete downloaded passage and verified cached account. Its device-generated take ID and transitions are written locally before capture and synced later, with an **Offline practice · Unverified** label. The three-take local limit is useful UX, not a claim that an altered app or another device cannot bypass it. The server consolidates practice history without upgrading offline starts into verified assessment starts.

Within a practice session, all three take records remain visible. Only the selected final audio is uploaded; replacing/discarding a local candidate requires confirmation and preserves its metadata. An assessed attempt cannot simply be discarded and restarted; the student can ask the teacher for another take. Upload retries always use the same take ID and never increase the take count.

## Session history and teacher-authorized retries

Store immutable identity/mode/start origin plus server-observed start time (where available), device time as non-authoritative context, and sequenced transitions: authorized/started, stopped, interrupted, failed, discarded, selected and received. Device-reported transitions are labelled as such. The server never accepts another student's identity, a changed assignment/mode, a fake teacher ID or a second final file under the same take ID.

The teacher sees counts and individual history, including starts with no received audio. Count distinct take IDs, not HTTP requests. An assessed retry is a teacher-owned, explicit, idempotent grant for one more take. It does not remove the prior take or its review. A grant cannot be duplicated by refresh/double tap. An assignment cannot have two active assessed sessions at once, including across devices. Abandoned/failed authorized sessions require an explicit teacher decision rather than silently restoring the allowance.

Builder's proposed recovery policy: granting a retry closes any earlier server-authorized capture session as Superseded (without claiming the remote microphone has stopped); this is an explicit teacher decision, not an automatic timeout refund. The old take remains eligible for a delayed upload, so a saved/queued file is never invalidated merely because its receipt was late. Each server-authorized assessed take has a monotonically increasing ordinal. Both old and new accepted audio retain their own history/review/expiry, and the current-final pointer is the highest accepted ordinal, never the last upload to arrive. A late old file cannot replace the newer final. A user interface cannot guarantee that a disconnected or modified device stops its microphone; the server guarantees one current capture authorization and records supersession honestly.

Extend the current final-file ledger from one file per assignment to one immutable file per take, with an assignment-level current-final pointer. For an explicitly authorized assessed retake, the newer selected final becomes current after server acceptance; the old accepted audio keeps its original expiry and review. It is never overwritten. Quotas count all retained final objects. Practice permits one selected uploaded final for the assignment in the initial implementation; additional practice after final acceptance requires a new assignment, not silent replacement.

## Durable local audio and synchronization

Scope metadata/files by Firebase project, account and assignment/take ID. Write metadata atomically and keep the actual file in app-private persistent storage. Recover unfinished sessions after restart; do not pretend a killed recorder is still active. Do not auto-resume capture. No audio queue entry is confirmed unless its file and metadata have been durably saved. If local saving fails, report the failure and do not claim submission or enable a false saved state.

After the student explicitly submits, retain an immutable queued payload and automatically retry while the app is open; expose **Sync now** through Saved work. Reuse the established foreground retry pattern, bounded backoff, single-flight request handling and account/lifecycle checks. Do not add closed-app background jobs. Preserve unknown/failed/corrupt queue entries for recovery. Do not delete a local unsent final on logout, network error, quota exhaustion or cleanup. A timed-out upload can have reached the server; obtain/reconcile an authoritative receipt before cleanup or allowing a replacement.

Show a confirmed received state only after the matching immutable file receipt is durably saved locally. Local sent-copy cleanup is a separate explicit action after receipt; never delete history. Student playback uses their app-private candidate or a securely fetched received copy. Teacher playback uses authorized gateway downloads and ephemeral private files cleared on leaving review/logout; no long-lived signed URL or shared media gallery file. Cache within a review session to avoid charging egress on every Play tap; stop/dispose the player when leaving or changing accounts.

Quiz answers retain their existing separate durable queue and grading behavior. The quiz can begin once the required audio candidate is durably saved; its answers may sync before the audio. Display **Recording pending** until audio is server-confirmed. For a read-aloud activity, show fully completed only once both the quiz submission and final audio are received. A graded quiz result remains available independently and is never presented as an oral-fluency score. An expired or retention-deleted accepted audio still satisfies historical receipt/completion; a pending upload does not.

Builder's proposed quiz/retake policy: once a valid candidate for this assignment has been durably saved, quiz eligibility and any existing quiz answers/result are preserved through retakes. Do not force students to repeat or replace immutable quiz submissions. Granting permission alone does not undo a completed activity. Starting a newly authorized assessed take makes that take the current required audio; show Retake pending until that ordinal is received, while retaining the quiz result and older recordings. A delayed upload of an older take remains accessible to the teacher but cannot satisfy the newer required ordinal. Cancelling/discarding a newer assessed take does not silently restore the old allowance; the teacher decides what to do next.

## Teacher review and feedback

Keep three teacher navigation tabs. Add a small **Recordings** section inside the selected student's detail screen, grouped by assignment. Show only the owning teacher's assignments, final status, duration, take count and expiry. Opening a recording shows Play/Pause, take history and one feedback box. **Save feedback** explicitly marks it Reviewed; the student can see that feedback with their submitted recording. Unsaved edits should warn before leaving. No hidden automatic grading or compulsory rubric in this milestone.

Teacher retry approval sits in the review options and confirms which student/assignment gets one additional assessed take. Preserve old feedback when a new final is uploaded; mark the new take Unreviewed. Download/playback errors leave feedback and the recording record intact. Expired/deleted audio shows Unavailable with its original receipt/history, not a broken play control. Seven-day expiry and quota notices remain concise; longer explanations go in Details.

## Server and safety boundaries

Firestore remains the assignment/teacher/student authority. Every start, sync, upload, review and retry-grant request verifies Firebase identity and current profile/assignment access. Only teachers write review/grants; students append permitted state changes to their own sessions. All quota/file/attempt limit and final-pointer updates use trusted transactional functions. Snapshot immutable read-aloud mode from the actual assignment, not client data. Client caches are not authorization.

Use an additive migration for the deployed foundation: preserve existing `recording_files`, quota counters, object paths, receipts and deletion leases. Legacy files can be surfaced as received audio without inventing a capture-attempt count. Never rerun the initial empty-bucket migration or zero counters. The existing storage/egress limits, 70/85/90% thresholds, private policy and 30-day object deletion apply. Teacher feedback/history remain metadata; audio expiry does not erase them. Operator monitoring/cleanup schedules remain required. Do not represent local tests as proof of live setup.

## Implementation and acceptance

Develop as three cohesive implementation tasks: (1) additive assignment modes and trusted attempt/retry/history/final APIs; (2) native recording, durable files/outbox and student UI; (3) teacher playback/feedback, integration, accessibility and regression review. Use a recording/player interface so ordinary unit/widget tests do not invoke real microphones or school accounts. Keep the existing theme, short copy, 320-pixel/200%-text layouts, confirmed logout and Back behavior.

Prove permission denial, missing audio claim, lost start response, recorder failure, stop/interruption/process restart, offline practice labels, failed local save, foreground upload retry, lost receipt, account switch, duplicate/multi-device starts, practice allowance, teacher retry double tap, quota/full storage, feedback authorization, expired audio and old download/migration compatibility. Real Postgres tests cover policy/allowance/final transitions; Firebase Rules tests cover optional assignment modes. Run full Flutter/backend/rules suites and the existing manual APK workflow only if the user starts it.

Android compilation plus real microphone/permission/audio-focus/encoder/player/low-end-phone tests are required before pilot acceptance. Hosted Firebase/Supabase authorization, migration, retention and quota checks remain owner-run deployment acceptance. No cloud deployment, merge or GitHub build dispatch without an explicit task to do so.

## Design check

A fresh read-only builder review identified two missing decisions: delayed old uploads after a teacher retry, and preservation of quiz eligibility/results through retakes. The proposed recovery and quiz policies above resolve both explicitly. These are builder proposals for user review, not claims of prior user decisions. No implementation has begun under this design.
