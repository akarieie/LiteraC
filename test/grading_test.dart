import 'package:flutter/material.dart';
import 'package:reading_practice/demo_repository.dart';
import 'package:reading_practice/screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/domain.dart';
import 'package:reading_practice/grading.dart';
import 'package:reading_practice/practice.dart';

class PendingRepository extends DemoRepository {
  @override
  Future<ReadingResult> submit(
    ReadingTask task,
    List<int> answers,
    String submissionId,
  ) async {
    throw const SubmissionPending();
  }
}

void main() {
  testWidgets(
    'accepted pending submission shows confirmation and returns from quiz',
    (tester) async {
      const task = ReadingTask(
        'task',
        ReadingMaterial(
          id: 'm',
          title: 'Passage',
          passage: 'Text',
          grade: 7,
          difficulty: 'Introductory',
          questions: [
            ReadingQuestion('Question?', ['A', 'B', 'C'], 'Main idea'),
          ],
        ),
        'student',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        QuizScreen(task: task, repository: PendingRepository()),
                  ),
                ),
                child: const Text('Open quiz'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open quiz'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('A'));
      await tester.tap(find.text('Submit answers'));
      await tester.pumpAndSettle();
      expect(find.text('Answers saved'), findsOneWidget);
      expect(find.textContaining('Awaiting grading.'), findsOneWidget);
      expect(find.textContaining('Submission not confirmed.'), findsNothing);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Open quiz'), findsOneWidget);
      expect(find.byType(QuizScreen), findsNothing);
    },
  );
  final assignment = <String, dynamic>{
    'studentId': 'student',
    'teacherId': 'teacher',
    'materialId': 'passage',
    'material': {
      'title': 'Rainwater',
      'grade': 7,
      'difficulty': 'Introductory',
      'language': 'English',
      'questions': [
        {'skill': 'Main idea'},
        {'skill': 'Inference'},
        {'skill': 'Main idea'},
      ],
    },
  };
  final key = <String, dynamic>{
    'keys': [0, 1, 2],
    'explanations': ['A', 'B', 'C'],
  };
  test(
    'teacher grading groups skill counts and preserves material context',
    () {
      final result = gradeSubmission(assignment, [0, 0, 2], key);
      expect(result['correct'], 2);
      expect(result['total'], 3);
      expect(result['skills'], {
        'Main idea': [2, 2],
        'Inference': [0, 1],
      });
      expect(result['feedback'], ['Correct: A', 'Review: B', 'Correct: C']);
      expect(result['grade'], 7);
      expect(result['studentId'], 'student');
      expect(result['attemptNumber'], 1);
    },
  );
  test(
    'grading rejects incomplete answers, invalid indices, and mismatched keys',
    () {
      expect(() => gradeSubmission(assignment, [0], key), throwsStateError);
      expect(
        () => gradeSubmission(assignment, [0, 3, 2], key),
        throwsStateError,
      );
      expect(
        () => gradeSubmission(
          assignment,
          [0, 1, 2],
          {
            'keys': [0],
            'explanations': ['A'],
          },
        ),
        throwsStateError,
      );
    },
  );
  test('pending submissions are not completed or overdue', () {
    final task = ReadingTask(
      'task',
      const ReadingMaterial(
        id: 'm',
        title: 'T',
        passage: 'P',
        grade: 7,
        difficulty: 'Introductory',
        questions: [],
      ),
      'student',
      submitted: true,
      dueAt: DateTime(2020),
    );
    expect(taskCompleted(task, []), isFalse);
    expect(taskStatus(task, [], DateTime(2026)), 'Awaiting grading');
  });
}
