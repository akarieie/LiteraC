import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/quiz_generator.dart';

void main() {
  test('accept five editable three-choice questions and reject bad keys', () {
    final questions = List.generate(
      5,
      (i) => <String, dynamic>{
        'prompt': 'Question $i',
        'options': ['First', 'Second', 'Third'],
        'key': 2,
        'skill': 'Inference',
        'explanation': 'Evidence from the passage.',
      },
    );
    final data = {'questions': questions};
    expect(QuizGenerator.parseQuestions(data), hasLength(5));
    for (final count in [1, 7, 20, 50, 51]) {
      final items = List.generate(
        count,
        (i) => {...questions.first, 'prompt': 'Question $i'},
      );
      final quiz = {'questions': items};
      if (count <= 50) {
        expect(QuizGenerator.parseQuestions(quiz, count: count), hasLength(count));
      } else {
        expect(
          () => QuizGenerator.parseQuestions(quiz, count: count),
          throwsFormatException,
        );
      }
    }
    questions.first['key'] = 3;
    expect(() => QuizGenerator.parseQuestions(data), throwsFormatException);
    questions.first['key'] = 0;
    questions.first['options'] = ['A', 'B', 'a'];
    expect(() => QuizGenerator.parseQuestions(data), throwsFormatException);
  });
}
