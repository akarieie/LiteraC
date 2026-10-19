> **Spark connected mode:** after a student submits, the task shows Awaiting grading. The teacher must open or refresh the workspace to grade, then the student refreshes to view the result. Demo mode still grades immediately. See [Firebase setup](FIREBASE.md).

# Core features and demo test guide

## Teacher → student → teacher

1. Sign in with Fill teacher account → Sign in. Open Materials.
2. Search or filter by Grade 7–10. Open a passage to preview its text, vocabulary and questions.
3. Tap Assign this material, choose the class, then Whole class or Alex. Optionally pick a due date and confirm. The original garden passage is already assigned; choose another sample to test a new assignment.
4. Sign out, fill the student account and sign in. Open Reading → To do. Open the new task, read it and complete the quiz.
5. Check Completed and Progress. Sign out and return as teacher. Open Students → Alex to see the recorded results and next-practice guidance.

Demo data survives role switching in the same running app but resets on app restart. Real cross-device storage still requires Firebase configuration. The sample passages are original demonstration content, not validated grade-level assessments.

## Author a material

Teachers can select Grade 7–10 and Introductory / Developing / Challenging difficulty, enter a passage and up to 10 questions, and add optional vocabulary in `word = meaning` lines. Each question has three options, one correct answer, an explanation and a skill tag. Preview material displays the draft and its correct answers without publishing it. Publishing creates an immutable material; create a new material to revise content.

Difficulty is a teacher-selected label. It is not an automatically measured reading level. Current authoring is English only.

## Suggestions

The app uses the latest three distinct-passage first attempts in the most recent grade/language/difficulty group. It considers a skill only after at least five questions have been answered for it. Among eligible skills, it selects the lowest accuracy with deterministic tie-breaking. If all eligible skills have no missed answers, it does not label a weakness. Repeated attempts on the same material do not add evidence. Already assigned or completed materials, other grades, other languages, and other difficulties are excluded from candidate suggestions.

The teacher must review the material and explicitly confirm assignment. If evidence or matching materials are missing, the app says so. These product rules are not validated diagnostic cutoffs, and there is no automatic promotion of difficulty.

To exercise a positive suggestion manually, create three different passages in the same grade/difficulty with two questions for one skill each, complete them with some missed answers, and leave a fourth matching passage unassigned. The teacher profile will then offer a reviewable candidate. Automated test fixtures perform this workflow with clearly sample data; the shipped demo does not prefill improvement scores.

## Progress interpretation

Recent skill evidence displays correct/answered counts for the current group. Score history lists individual activity results with dates, grades and difficulty tags. The app does not claim that differing passage scores prove learning gains or provide an official reading level. School-reviewed baseline/follow-up materials remain a separate evaluation task.

## Assignment behavior

- Class or individual recipients must be enrolled; only the owning teacher can assign the material.
- One assignment per class/material/student. Whole-class assignment skips recipients already assigned. Repeated all-duplicate requests show an error rather than creating more work.
- Due dates use the teacher device’s local date at 11:59 PM and are stored as timestamps. Student displays use their device timezone. Overdue practice stays open.
- Task status is recalculated when the screen refreshes or rebuilds. A completed task is Completed even after its due date.
- In connected mode, student answers are immutable; the owning teacher grades them on opening/refreshing the workspace. Students refresh afterward for results. Sample mode grades immediately in memory.

Local draft recovery is described in RECOVERY.md. A durable offline submission queue, bookmarks, automatic difficulty advancement, private teacher notes and separate role APKs remain future work.
