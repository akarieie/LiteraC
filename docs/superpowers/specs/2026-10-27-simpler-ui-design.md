# Simpler LiteraC interface

Approved: user accepted the interactive student/teacher preview and requested implementation, 27 October 2026.

Keep the existing Flutter app, logo, sage/peach palette and features. Reduce routine explanatory copy and duplicate controls; do not shorten reading passages, questions, vocabulary definitions or teacher feedback.

Student navigation: Reading, Saved work, Progress. Merge the redundant Home/Reading destinations into Reading. Saved work groups Downloads and Submissions and remains accessible during cloud errors/offline startup. Header contains logo/name and Account only. Refresh remains available through pull-to-refresh/retry and explicit refresh in relevant saved-item menus. Log out lives in Account and still requires confirmation; Back never logs out.

Teacher navigation: Classes, Materials, Students. Remove the duplicate overview destination and marketing cards. Class actions/code and enrollment requests are grouped with their class. Materials has one New action, search/grade filtering and a Drafts entry. Student progress and teacher-confirmed suggestions remain accessible.

Cards have one primary action. Activity/download/submission overflow menus group secondary actions. Graded saved work opens its result first; passage/answer review, refresh, details and removal remain available through menus where relevant. Confirm removal and preserve answer drafts and queued work. Do not add unsupported deletion/archive or recording features.

Use concise visible states: Saved offline, Waiting to send, Sending, Awaiting grading, Graded, Needs attention. Save failures and actionable errors stay visible. Put routine timestamps, longer storage/offline explanations and technical details in Details/help. Preserve the distinction between local save and server receipt; keep stale-feedback notice. Demo data remains labeled. No automatic cloud sync beyond the approved foreground coordinator.

Account keeps name editing, email, role, reset password and confirmed logout, with less repeated explanatory text. Reading keeps text size, position recovery, vocabulary and quiz action. Support narrow 320px phones and enlarged text; use wrapping controls and accessible labeled menu buttons.

Implementation uses existing backend, models and dependencies. The mockup contains sample data only; no sample metrics are introduced into real app records. Existing grade/skill data remains the source of progress displays. Build on the PR12 implementation without merging branches or dispatching GitHub Actions. PR12 was merged by the user during this task; delivery targets current main. Prototype is visual guidance, not a demand for literal screen height or fictional content.
