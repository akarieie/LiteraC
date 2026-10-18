/// Runs on the signed-in teacher's device. Security Rules restrict result writes
/// to that teacher; students never receive the answer-key document.
Map<String, dynamic> gradeSubmission(
  Map<String, dynamic> assignment,
  List<int> answers,
  Map<String, dynamic> answerKey,
) {
  final material = Map<String, dynamic>.from(assignment['material'] as Map);
  final questions = material['questions'] as List;
  final keys = List<int>.from(answerKey['keys'] as List);
  final explanations = List<String>.from(answerKey['explanations'] as List);
  if (answers.length != questions.length ||
      keys.length != questions.length ||
      explanations.length != questions.length ||
      answers.any((a) => a < 0 || a > 2)) {
    throw StateError('This submission or answer key is incomplete.');
  }
  var correct = 0;
  final skills = <String, List<int>>{};
  final feedback = <String>[];
  for (var i = 0; i < questions.length; i++) {
    final q = Map<String, dynamic>.from(questions[i] as Map);
    final right = answers[i] == keys[i];
    if (right) correct++;
    final counts = skills.putIfAbsent(q['skill'] as String, () => [0, 0]);
    counts[0] += right ? 1 : 0;
    counts[1]++;
    feedback.add('${right ? "Correct" : "Review"}: ${explanations[i]}');
  }
  return {
    'studentId': assignment['studentId'],
    'teacherId': assignment['teacherId'],
    'materialId': assignment['materialId'],
    'title': material['title'],
    'grade': material['grade'],
    'difficulty': material['difficulty'],
    'language': material['language'],
    'correct': correct,
    'total': questions.length,
    'skills': skills,
    'feedback': feedback,
    'attemptNumber': 1,
  };
}
