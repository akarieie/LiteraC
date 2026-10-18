import 'domain.dart';

const readingDifficulties = ['Introductory', 'Developing', 'Challenging'];
const readingSkills = [
  'Main idea',
  'Supporting details',
  'Inference',
  'Vocabulary',
];

bool taskCompleted(ReadingTask task, List<ReadingResult> results) => results
    .any((r) => r.assignmentId == task.id && r.studentId == task.studentId);
String taskStatus(ReadingTask task, List<ReadingResult> results, DateTime now) {
  if (taskCompleted(task, results)) {
    return 'Completed';
  }
  if (task.submitted) return 'Awaiting grading';
  if (task.dueAt != null && task.dueAt!.isBefore(now)) {
    return 'Overdue';
  }
  return 'To do';
}

String calendarDate(DateTime d) =>
    '${d.toLocal().year}-${d.toLocal().month.toString().padLeft(2, '0')}-${d.toLocal().day.toString().padLeft(2, '0')}';

class PracticeEvidence {
  const PracticeEvidence({required this.history, required this.skills});
  final List<ReadingResult> history;
  final Map<String, List<int>> skills;
  ReadingResult? get latest => history.isEmpty ? null : history.last;
}

PracticeEvidence practiceEvidence(List<ReadingResult> data) {
  final all = data.where((r) => r.attemptNumber == 1).toList()
    ..sort((a, b) {
      final byDate = a.createdAt.compareTo(b.createdAt);
      return byDate == 0 ? a.id.compareTo(b.id) : byDate;
    });
  if (all.isEmpty) {
    return const PracticeEvidence(history: [], skills: {});
  }
  final seen = <String>{};
  final distinct = all
      .where(
        (r) => seen.add(r.materialId.isEmpty ? r.assignmentId : r.materialId),
      )
      .toList();
  final latest = distinct.last;
  final comparable = distinct
      .where(
        (r) =>
            r.grade == latest.grade &&
            r.language == latest.language &&
            r.difficulty == latest.difficulty,
      )
      .toList();
  final recent = comparable.reversed.take(3).toList().reversed.toList();
  final counts = <String, List<int>>{};
  for (final r in recent) {
    for (final e in r.skills.entries) {
      final c = counts.putIfAbsent(e.key, () => [0, 0]);
      c[0] += e.value[0];
      c[1] += e.value[1];
    }
  }
  return PracticeEvidence(history: recent, skills: counts);
}

class PracticeSuggestion {
  const PracticeSuggestion(this.explanation, {this.material, this.skill});
  final String explanation;
  final ReadingMaterial? material;
  final String? skill;
}

PracticeSuggestion suggestPractice({
  required String studentId,
  required List<ReadingResult> results,
  required List<ReadingTask> tasks,
  required List<ReadingMaterial> materials,
}) {
  final evidence = practiceEvidence(
    results.where((r) => r.studentId == studentId).toList(),
  );
  if (evidence.latest == null) {
    return const PracticeSuggestion(
      'No quiz results yet. Assign an introductory activity and review the student’s results.',
    );
  }
  final eligible =
      evidence.skills.keys.where((s) => evidence.skills[s]![1] >= 5).toList()
        ..sort((a, b) {
          final x = evidence.skills[a]!, y = evidence.skills[b]!;
          final order = (x[0] * y[1]).compareTo(y[0] * x[1]);
          return order == 0 ? a.compareTo(b) : order;
        });
  if (eligible.isEmpty) {
    return const PracticeSuggestion(
      'More evidence needed: answer at least five questions for a skill across the latest three distinct-passage first attempts in the same grade, language, and difficulty.',
    );
  }
  if (evidence.skills[eligible.first]![0] ==
      evidence.skills[eligible.first]![1]) {
    return const PracticeSuggestion(
      'No missed answers among skills with enough evidence. The teacher can select further practice.',
    );
  }
  final skill = eligible.first, latest = evidence.latest!;
  final counts = evidence.skills[skill]!;
  final assigned = tasks
      .where((t) => t.studentId == studentId)
      .map((t) => t.material.id)
      .toSet();
  final candidates =
      materials
          .where(
            (m) =>
                m.grade == latest.grade &&
                m.language == latest.language &&
                m.difficulty == latest.difficulty &&
                m.questions.any((q) => q.skill == skill) &&
                !assigned.contains(m.id) &&
                !results.any(
                  (r) => r.studentId == studentId && r.materialId == m.id,
                ),
          )
          .toList()
        ..sort((a, b) => a.id.compareTo(b.id));
  final reason =
      '$skill: ${counts[0]}/${counts[1]} correct in recent activities.';
  if (candidates.isEmpty) {
    return PracticeSuggestion(
      '$reason No unassigned matching material. Create or select a suitable passage.',
      skill: skill,
    );
  }
  return PracticeSuggestion(
    '$reason Review this material before assigning it.',
    skill: skill,
    material: candidates.first,
  );
}
