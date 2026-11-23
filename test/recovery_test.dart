import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/auth.dart';
import 'package:reading_practice/demo_repository.dart';
import 'package:reading_practice/domain.dart';
import 'package:reading_practice/local_work.dart';
import 'package:reading_practice/screens.dart';

class DelayedPublishRepository extends DemoRepository {
  final completion = Completer<void>();
  @override
  Future<void> publish({
    required String title,
    required String passage,
    required int grade,
    required String difficulty,
    required List<ReadingQuestion> questions,
    required List<int> keys,
    required List<String> explanations,
    Map<String, String> vocabulary = const {},
  }) async {
    await completion.future;
    await super.publish(
      title: title,
      passage: passage,
      grade: grade,
      difficulty: difficulty,
      questions: questions,
      keys: keys,
      explanations: explanations,
      vocabulary: vocabulary,
    );
  }
}

class RecoveryRepository extends DemoRepository {
  RecoveryRepository({super.workStore});
  bool failSubmission = true;
  @override
  Future<ReadingResult> submit(
    ReadingTask task,
    List<int> answers,
    String submissionId,
  ) async {
    if (failSubmission) {
      throw StateError('offline');
    }
    throw const SubmissionPending();
  }
}

ReadingTask task() => ReadingTask(
  'recover-task',
  ReadingMaterial(
    id: 'm',
    title: 'Long passage',
    passage: List.filled(
      80,
      'Read slowly and notice the supporting details.',
    ).join('\n'),
    grade: 7,
    difficulty: 'Introductory',
    questions: const [
      ReadingQuestion('Question?', ['A', 'B', 'C'], 'Main idea'),
    ],
  ),
  'student-demo',
);
Future<void> mount(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(MaterialApp(home: child));
  await tester.pumpAndSettle();
}

Future<void> reveal(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

Map<String, dynamic> materialData() => {
  'title': 'Saved lesson',
  'passage': 'A class collects rainwater.',
  'vocabulary': 'evidence = A supporting detail',
  'grade': 10,
  'difficulty': 'Developing',
  'questions': [
    {
      'prompt': 'What is collected?',
      'options': ['Rainwater', 'Paper', 'Soil'],
      'key': 0,
      'skill': 'Supporting details',
      'explanation': 'The passage says rainwater.',
    },
  ],
};
void main() {
  testWidgets(
    'reading restores scroll position and text size after reopening',
    (tester) async {
      final store = MemoryWorkStore(),
          repo = DemoRepository(workStore: MemoryWorkStore());
      final userRepo = DemoRepository(workStore: store);
      await userRepo.signIn(DemoAccounts.studentEmail, DemoAccounts.password);
      await mount(tester, ReadingScreen(task: task(), repository: userRepo));
      tester.widget<Slider>(find.byType(Slider)).onChanged!(24);
      await tester.pump();
      await tester.drag(find.byType(ListView), const Offset(0, -500));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      final saved = await userRepo.localWork!.read('reading', task().id);
      expect(saved!['position'], greaterThan(0));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await repo.signIn(
        DemoAccounts.teacherEmail,
        DemoAccounts.password,
      ); // unrelated session cannot read it
      expect(await repo.localWork!.read('reading', task().id), isNull);
      await mount(tester, ReadingScreen(task: task(), repository: userRepo));
      final view = tester.widget<ListView>(find.byType(ListView));
      expect(
        view.controller!.offset,
        closeTo((saved['position'] as num).toDouble(), 2),
      );
      await tester.drag(find.byType(ListView), const Offset(0, 2000));
      await tester.pumpAndSettle();
      expect(tester.widget<Slider>(find.byType(Slider)).value, 24);
    },
  );
  testWidgets(
    'quiz answers and submission id survive reopening; failed send retains them',
    (tester) async {
      final repo = RecoveryRepository();
      await repo.signIn(DemoAccounts.studentEmail, DemoAccounts.password);
      await mount(tester, QuizScreen(task: task(), repository: repo));
      await tester.tap(find.text('B'));
      await tester.pumpAndSettle();
      final saved = await repo.localWork!.read('quiz', task().id);
      expect(saved!['answers'], [1]);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await mount(tester, QuizScreen(task: task(), repository: repo));
      expect(
        find.descendant(
          of: find.widgetWithText(OutlinedButton, 'B'),
          matching: find.byIcon(Icons.check),
        ),
        findsOneWidget,
      );
      await reveal(tester, find.text('Submit answers'));
      await tester.tap(find.text('Submit answers'));
      await tester.pumpAndSettle();
      final retry = await repo.localWork!.read('quiz', task().id);
      expect(retry!['submissionId'], saved['submissionId']);
      expect(retry['answers'], [1]);
      expect(
        find.text('Submission not confirmed. Check your connection and retry.'),
        findsOneWidget,
      );
    },
  );
  testWidgets(
    'confirmed receipt clears quiz draft and lifecycle callbacks do not recreate it',
    (tester) async {
      final repo = RecoveryRepository()..failSubmission = false;
      await repo.signIn(DemoAccounts.studentEmail, DemoAccounts.password);
      await mount(tester, QuizScreen(task: task(), repository: repo));
      await tester.tap(find.text('A'));
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Submit answers'));
      await tester.tap(find.text('Submit answers'));
      await tester.pumpAndSettle();
      expect(find.text('Answers saved'), findsOneWidget);
      expect(await repo.localWork!.read('quiz', task().id), isNull);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(await repo.localWork!.read('quiz', task().id), isNull);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    },
  );
  testWidgets(
    'teacher draft restores all fields, autosaves edits, and clears after publishing',
    (tester) async {
      final repo = DemoRepository();
      await repo.signIn(DemoAccounts.teacherEmail, DemoAccounts.password);
      await repo.localWork!.write('material', 'draft-id', materialData());
      await mount(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      MaterialEditor(repository: repo, draftId: 'draft-id'),
                ),
              ),
              child: const Text('Open draft'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open draft'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('material-title')))
            .controller!
            .text,
        'Saved lesson',
      );
      await tester.enterText(
        find.byKey(const Key('material-title')),
        'Updated lesson',
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      final saved = await repo.localWork!.read('material', 'draft-id');
      expect(saved!['title'], 'Updated lesson');
      expect((saved['questions'] as List).first['key'], 0);
      await reveal(tester, find.text('Publish material'));
      await tester.tap(find.text('Publish material'));
      await tester.pumpAndSettle();
      expect((await repo.materials()).last.title, 'Updated lesson');
      expect(await repo.localWork!.read('material', 'draft-id'), isNull);
    },
  );
  testWidgets(
    'saved draft library is account-scoped; deletion affects only local draft',
    (tester) async {
      final store = MemoryWorkStore(),
          repo = DemoRepository(workStore: MemoryWorkStore());
      final teacherRepo = DemoRepository(workStore: store);
      await teacherRepo.signIn(
        DemoAccounts.teacherEmail,
        DemoAccounts.password,
      );
      await teacherRepo.localWork!.write(
        'material',
        'draft-id',
        materialData(),
      );
      await repo.signIn(DemoAccounts.studentEmail, DemoAccounts.password);
      expect(await repo.localWork!.list('material'), isEmpty);
      await mount(tester, MaterialDraftsScreen(repository: teacherRepo));
      expect(find.text('Saved lesson'), findsOneWidget);
      final count = (await teacherRepo.materials()).length;
      await tester.tap(find.byTooltip('Delete draft'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete draft'));
      await tester.pumpAndSettle();
      expect(await teacherRepo.localWork!.list('material'), isEmpty);
      expect((await teacherRepo.materials()).length, count);
    },
  );
  for (final succeeds in [true, false]) {
    testWidgets(
      'publishing blocks Back and restores navigation after ${succeeds ? "success" : "failure"}',
      (tester) async {
        final repo = DelayedPublishRepository();
        await repo.signIn(DemoAccounts.teacherEmail, DemoAccounts.password);
        await repo.localWork!.write('material', 'draft-id', materialData());
        final initialCount = (await repo.materials()).length;
        await mount(
          tester,
          Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        MaterialEditor(repository: repo, draftId: 'draft-id'),
                  ),
                ),
                child: const Text('Open draft'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open draft'));
        await tester.pumpAndSettle();
        await reveal(tester, find.text('Publish material'));
        await tester.tap(find.text('Publish material'));
        await tester.pumpAndSettle();

        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(MaterialEditor), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(MaterialEditor), findsOneWidget);
        expect(await repo.localWork!.read('material', 'draft-id'), isNotNull);
        expect((await repo.materials()).length, initialCount);

        if (succeeds) {
          repo.completion.complete();
        } else {
          repo.completion.completeError(StateError('offline'));
        }
        await tester.pumpAndSettle();

        if (succeeds) {
          expect(find.byType(MaterialEditor), findsNothing);
          expect(await repo.localWork!.read('material', 'draft-id'), isNull);
          expect((await repo.materials()).length, initialCount + 1);
        } else {
          expect(find.byType(MaterialEditor), findsOneWidget);
          expect(find.text('Publish material'), findsOneWidget);
          expect(await repo.localWork!.read('material', 'draft-id'), isNotNull);
          expect((await repo.materials()).length, initialCount);
          await tester.pageBack();
          await tester.pumpAndSettle();
          expect(find.byType(MaterialEditor), findsNothing);
        }
      },
    );
  }
}
