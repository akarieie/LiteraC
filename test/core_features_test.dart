import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/auth.dart';
import 'package:reading_practice/core_widgets.dart';
import 'package:reading_practice/demo_repository.dart';
import 'package:reading_practice/domain.dart';
import 'package:reading_practice/practice.dart';
import 'package:reading_practice/screens.dart';
import 'core_fixture.dart';

ReadingResult result(
  String id,
  int correct, {
  int grade = 7,
  String difficulty = 'Introductory',
  String language = 'English',
  String? materialId,
  int attempt = 1,
}) => ReadingResult(
  id: id,
  assignmentId: id,
  studentId: 'student-demo',
  title: 'Activity $id',
  correct: correct,
  total: 2,
  skills: {
    'Inference': [correct, 2],
  },
  feedback: const [],
  attemptNumber: attempt,
  createdAt: DateTime(2026, 1, int.parse(id)),
  materialId: materialId ?? id,
  grade: grade,
  difficulty: difficulty,
  language: language,
);
ReadingMaterial candidate(
  String id, {
  int grade = 7,
  String difficulty = 'Introductory',
}) => ReadingMaterial(
  id: id,
  title: 'Practice $id',
  passage: 'A teacher-reviewed passage.',
  grade: grade,
  difficulty: difficulty,
  questions: const [
    ReadingQuestion('Why?', ['A', 'B', 'C'], 'Inference'),
  ],
);

Future<void> reveal(WidgetTester tester, Finder finder) async {
  await tester.pumpAndSettle();
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      250,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

void main() {
  test(
    'suggestions require evidence and do not use other grades or retakes',
    () {
      final history = [
        result('1', 0),
        result('2', 0),
        result('3', 0, grade: 10),
        result('4', 0, attempt: 2),
      ];
      final suggestion = suggestPractice(
        studentId: 'student-demo',
        results: history,
        tasks: [],
        materials: [candidate('next')],
      );
      expect(suggestion.material, isNull);
      expect(suggestion.explanation, contains('More evidence needed'));
    },
  );
  test(
    'recommendation uses distinct passages, and excludes assigned or completed material',
    () {
      final history = [
        result('1', 0),
        result('2', 1),
        result('3', 0),
        result('4', 2, materialId: '3'),
      ];
      final excluded = candidate('already-assigned'), next = candidate('next');
      final suggestion = suggestPractice(
        studentId: 'student-demo',
        results: history,
        tasks: [ReadingTask('t', excluded, 'student-demo')],
        materials: [
          candidate('wrong-grade', grade: 10),
          candidate('wrong-level', difficulty: 'Challenging'),
          candidate('1'),
          excluded,
          next,
        ],
      );
      expect(suggestion.material?.id, 'next');
      expect(suggestion.explanation, contains('1/6 correct'));
      expect(practiceEvidence(history).history.length, 3);
    },
  );
  test('perfect eligible results do not produce a weakness recommendation', () {
    final suggestion = suggestPractice(
      studentId: 'student-demo',
      results: [result('1', 2), result('2', 2), result('3', 2)],
      tasks: [],
      materials: [candidate('next')],
    );
    expect(suggestion.material, isNull);
    expect(suggestion.explanation, contains('No missed answers'));
  });
  test('completion overrides overdue status', () {
    final task = ReadingTask(
      '1',
      candidate('m'),
      'student-demo',
      dueAt: DateTime(2025),
    );
    expect(taskStatus(task, [], DateTime(2026)), 'Overdue');
    expect(taskStatus(task, [result('1', 1)], DateTime(2026)), 'Completed');
  });
  test(
    'individual assignment retains due date and rejects duplicate and unenrolled targets',
    () async {
      final repo = DemoRepository();
      await repo.signIn(DemoAccounts.teacherEmail, DemoAccounts.password);
      final material = (await repo.materials()).last;
      final due = DateTime.now().add(const Duration(days: 7));
      await repo.assign(
        material.id,
        'class-demo',
        studentId: 'student-demo',
        dueAt: due,
      );
      final task = (await repo.tasks()).last;
      expect(task.dueAt, due);
      expect(task.classId, 'class-demo');
      await expectLater(
        repo.assign(material.id, 'class-demo', studentId: 'student-demo'),
        throwsStateError,
      );
      await expectLater(
        repo.assign(material.id, 'class-demo', studentId: 'not-enrolled'),
        throwsStateError,
      );
      await expectLater(
        repo.assign(material.id, 'class-demo', dueAt: DateTime(2020)),
        throwsStateError,
      );
      expect((await repo.classes()).first.studentName('student-demo'), 'Alex');
    },
  );
  testWidgets('teacher previews and assigns material to a named student', (
    tester,
  ) async {
    final repo = DemoRepository();
    final user = await repo.signIn(
      DemoAccounts.teacherEmail,
      DemoAccounts.password,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(repository: repo, user: user),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Materials'));
    await tester.pumpAndSettle();
    await reveal(tester, find.text('A headline worth checking'));
    await tester.tap(find.text('A headline worth checking'));
    await tester.pumpAndSettle();
    expect(find.text('Material preview'), findsOneWidget);
    await reveal(tester, find.text('Assign this material'));
    await tester.tap(find.text('Assign this material'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Whole class'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alex').last);
    await tester.pumpAndSettle();
    final button = find.widgetWithText(FilledButton, 'Assign reading');
    await reveal(tester, button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect((await repo.tasks()).last.material.grade, 10);
    expect((await repo.tasks()).last.studentId, 'student-demo');
  });
  testWidgets('student filters completed tasks without losing result history', (
    tester,
  ) async {
    final repo = DemoRepository();
    final user = await repo.signIn(
      DemoAccounts.studentEmail,
      DemoAccounts.password,
    );
    final task = (await repo.tasks()).first;
    await repo.submit(task, [1, 0, 0, 1, 2], 'first');
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(repository: repo, user: user),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reading'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Filter activities'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'To do'),
    );
    await tester.pumpAndSettle();
    expect(find.text('A garden, a small change'), findsNothing);
    await tester.tap(find.byTooltip('Filter activities'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'Completed'),
    );
    await tester.pumpAndSettle();
    expect(find.text('A garden, a small change'), findsOneWidget);
    await tester.tap(find.text('Progress'));
    await tester.pumpAndSettle();
    expect(find.text('Reading skills'), findsOneWidget);
  });
  testWidgets('draft preview displays answers without publishing', (
    tester,
  ) async {
    final repo = DemoRepository();
    await repo.signIn(DemoAccounts.teacherEmail, DemoAccounts.password);
    final count = (await repo.materials()).length;
    final material = candidate('draft');
    await tester.pumpWidget(
      MaterialApp(
        home: MaterialPreviewScreen(
          material: material,
          keys: const [0],
          explanations: const ['Supported by the passage.'],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Correct: A'), findsOneWidget);
    expect((await repo.materials()).length, count);
  });
  testWidgets(
    'suggested practice is not assigned until the teacher reviews and confirms',
    (tester) async {
      final repo = await makeProgressDemo();
      final user = (await repo.currentUser())!;
      final before = (await repo.tasks()).length;
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(repository: repo, user: user),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Students'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Alex'));
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Review suggested practice'));
      expect((await repo.tasks()).length, before);
      await tester.tap(find.text('Review suggested practice'));
      await tester.pumpAndSettle();
      expect(find.text('Material preview'), findsOneWidget);
      expect((await repo.tasks()).length, before);
      await reveal(tester, find.text('Assign this material'));
      await tester.tap(find.text('Assign this material'));
      await tester.pumpAndSettle();
      final confirm = find.widgetWithText(FilledButton, 'Assign reading');
      await reveal(tester, confirm);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect((await repo.tasks()).length, before + 1);
      expect((await repo.tasks()).last.studentId, 'student-demo');
    },
  );
  testWidgets(
    'editor validates off-screen fields before preview and preserves draft vocabulary',
    (tester) async {
      final repo = DemoRepository();
      await repo.signIn(DemoAccounts.teacherEmail, DemoAccounts.password);
      final count = (await repo.materials()).length;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => MaterialEditor(repository: repo),
                  ),
                ),
                child: const Text('Open editor'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open editor'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Preview material'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Preview material'));
      await tester.pumpAndSettle();
      expect(
        find.text('Enter a title (up to 200 characters).'),
        findsOneWidget,
      );
      expect(find.text('Material preview'), findsNothing);
      await tester.scrollUntilVisible(
        find.byKey(const Key('material-title')),
        -400,
        scrollable: find.byType(Scrollable).first,
      );
      Future<void> fill(String key, String value) async {
        final field = find.byKey(ValueKey(key));
        await reveal(tester, field);
        await tester.enterText(field, value);
        await tester.pumpAndSettle();
      }

      await fill('material-title', 'A complete draft');
      await fill('material-passage', 'Evidence can help explain a decision.');
      await fill(
        'material-vocabulary',
        'evidence = Information supporting a claim.',
      );
      await fill('question-0-prompt', 'What can help explain a decision?');
      await fill('question-0-option-0', 'Evidence');
      await fill('question-0-option-1', 'A guess');
      await fill('question-0-option-2', 'A slogan');
      await fill('question-0-explanation', 'The passage identifies evidence.');
      await reveal(tester, find.text('Preview material'));
      await tester.tap(find.text('Preview material'));
      await tester.pumpAndSettle();
      expect(find.text('Material preview'), findsOneWidget);
      expect(find.text('Information supporting a claim.'), findsOneWidget);
      expect((await repo.materials()).length, count);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('This field is required.'), findsNothing);
      await reveal(tester, find.text('Publish material'));
      await tester.tap(find.text('Publish material'));
      await tester.pumpAndSettle();
      expect((await repo.materials()).length, count + 1);
      expect(
        (await repo.materials()).last.vocabulary['evidence'],
        'Information supporting a claim.',
      );
    },
  );
}
