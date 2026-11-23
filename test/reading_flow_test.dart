import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/demo_repository.dart';
import 'package:reading_practice/domain.dart';
import 'package:reading_practice/auth.dart';
import 'package:reading_practice/main.dart';

void main() {
  test(
    'quiz grades skills, blocks incomplete answers and duplicate attempts',
    () async {
      final repo = DemoRepository();
      await repo.signIn(DemoAccounts.studentEmail, DemoAccounts.password);
      final task = (await repo.tasks()).first;
      await expectLater(repo.submit(task, [1], 'bad'), throwsStateError);
      final result = await repo.submit(task, [1, 0, 0, 1, 2], 'first');
      expect(result.correct, 5);
      expect(result.skills['Supporting details'], [2, 2]);
      expect(await repo.submit(task, [0, 0, 0, 0, 0], 'first'), same(result));
      await expectLater(
        repo.submit(task, [1, 0, 0, 1, 2], 'second'),
        throwsStateError,
      );
      expect((await repo.results()).length, 1);
    },
  );
  test('teacher sees student result after switching roles', () async {
    final repo = DemoRepository();
    await repo.signIn(DemoAccounts.studentEmail, DemoAccounts.password);
    await repo.submit((await repo.tasks()).first, [1, 0, 0, 1, 2], 'first');
    await repo.signOut();
    final teacher = await repo.signIn(
      DemoAccounts.teacherEmail,
      DemoAccounts.password,
    );
    expect(teacher.role, UserRole.teacher);
    expect((await repo.results()).single.correct, 5);
  });
  test(
    'teacher publishes Grade 10 content and assigns it to an enrolled class',
    () async {
      final repo = DemoRepository();
      await repo.signIn(DemoAccounts.teacherEmail, DemoAccounts.password);
      await repo.publish(
        title: 'Grade 10 practice',
        passage: 'An original passage.',
        grade: 10,
        difficulty: 'Teacher-selected: introductory',
        questions: [
          const ReadingQuestion('Which detail?', [
            'A',
            'B',
            'C',
          ], 'Supporting details'),
        ],
        keys: [2],
        explanations: ['C is supported by the passage.'],
      );
      final material = (await repo.materials()).last;
      await repo.assign(material.id, (await repo.classes()).first.id);
      await repo.signOut();
      await repo.signIn(DemoAccounts.studentEmail, DemoAccounts.password);
      final task = (await repo.tasks()).last;
      expect(task.material.grade, 10);
      final result = await repo.submit(task, [2], 'grade-10-result');
      expect(result.correct, 1);
      expect(result.feedback.single, 'C is supported by the passage.');
    },
  );
  testWidgets('student can read, answer, and review a passage', (tester) async {
    await tester.pumpWidget(ReadingApp(repository: DemoRepository()));
    await tester.pumpAndSettle();
    if (find.byKey(const Key('welcome-continue')).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(const Key('welcome-continue')));
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(find.text('Fill student account'));
    await tester.tap(find.text('Fill student account'));
    await tester.pump();
    await tester.ensureVisible(find.text('Sign in'));
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Read').first);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Start quiz'), 400);
    await tester.tap(find.text('Start quiz'));
    await tester.pumpAndSettle();
    final choices = [
      'Students solved a garden problem by using water carefully.',
      'The leaking tap',
      'They probably needed extra care.',
      'Things needed to support an activity',
      'Recording and saving collected rainwater',
    ];
    for (final choice in choices) {
      await tester.scrollUntilVisible(find.text(choice), 200);
      await tester.ensureVisible(find.text(choice));
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
    }
    await tester.scrollUntilVisible(find.text('Submit answers'), 200);
    await tester.tap(find.text('Submit answers'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Saved work'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submissions'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('View result'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View result'));
    await tester.pumpAndSettle();
    expect(find.text('5 / 5'), findsOneWidget);
    expect(find.text('Let’s review'), findsOneWidget);
    expect(find.byType(MaterialApp), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
