import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'domain.dart';

String taskSignature(ReadingTask task) => sha256
    .convert(
      utf8.encode(
        jsonEncode({
          'id': task.material.id,
          'passage': task.material.passage,
          'questions': task.material.questions.map((q) => q.toMap()).toList(),
        }),
      ),
    )
    .toString();

class ReadingWork {
  const ReadingWork(this.position, this.textSize);
  final double position, textSize;
  Map<String, dynamic> toMap(ReadingTask task) => {
    'signature': taskSignature(task),
    'position': position,
    'textSize': textSize,
  };
  static ReadingWork? restore(Map<String, dynamic>? data, ReadingTask task) {
    if (data == null || data['signature'] != taskSignature(task)) {
      return null;
    }
    final pos = data['position'], size = data['textSize'];
    if (pos is! num ||
        size is! num ||
        !pos.isFinite ||
        !size.isFinite ||
        pos < 0 ||
        pos > 10000000 ||
        size < 16 ||
        size > 28) {
      throw const FormatException('Reading position cannot be restored.');
    }
    return ReadingWork(pos.toDouble(), size.toDouble());
  }
}

class QuizWork {
  const QuizWork(this.answers, this.submissionId);
  final List<int> answers;
  final String submissionId;
  Map<String, dynamic> toMap(ReadingTask task) => {
    'signature': taskSignature(task),
    'answers': List<int>.of(answers),
    'submissionId': submissionId,
  };
  static QuizWork? restore(Map<String, dynamic>? data, ReadingTask task) {
    if (data == null || data['signature'] != taskSignature(task)) {
      return null;
    }
    final a = data['answers'], id = data['submissionId'];
    if (a is! List ||
        a.length != task.material.questions.length ||
        id is! String ||
        id.isEmpty ||
        id.length > 500) {
      throw const FormatException('Quiz draft cannot be restored.');
    }
    for (var i = 0; i < a.length; i++) {
      if (a[i] is! int ||
          a[i] < -1 ||
          a[i] >= task.material.questions[i].options.length) {
        throw const FormatException('Invalid saved answer.');
      }
    }
    return QuizWork(List<int>.from(a), id);
  }
}

List<Map<String, dynamic>> restoreMaterialDraft(Map<String, dynamic> data) {
  final questions = data['questions'];
  if (data['title'] is! String ||
      data['passage'] is! String ||
      data['vocabulary'] is! String ||
      ![7, 8, 9, 10].contains(data['grade']) ||
      ![
        'Introductory',
        'Developing',
        'Challenging',
      ].contains(data['difficulty']) ||
      questions is! List ||
      questions.isEmpty ||
      questions.length > maxQuizQuestions) {
    throw const FormatException('Invalid material draft.');
  }
  return questions.map((q) {
    final m = Map<String, dynamic>.from(q as Map), options = q['options'];
    if (m['prompt'] is! String ||
        m['explanation'] is! String ||
        options is! List ||
        options.length != 3 ||
        options.any((o) => o is! String) ||
        ![0, 1, 2].contains(m['key']) ||
        ![
          'Main idea',
          'Supporting details',
          'Inference',
          'Vocabulary',
        ].contains(m['skill'])) {
      throw const FormatException('Invalid saved question.');
    }
    return m;
  }).toList();
}
