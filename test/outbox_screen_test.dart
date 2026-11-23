import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/demo_repository.dart';
import 'package:reading_practice/auth.dart';
import 'package:reading_practice/domain.dart';
import 'package:reading_practice/local_work.dart';
import 'package:reading_practice/screens.dart';
import 'package:reading_practice/outbox_scope.dart';
import 'package:reading_practice/submission_outbox.dart';

class OfflineRepository extends DemoRepository {
  OfflineRepository({super.downloadStore});
  @override
  Future<List<ReadingTask>> tasks() async => throw StateError('offline');
  @override
  Future<ReadingResult> submit(
    ReadingTask task,
    List<int> answers,
    String id,
  ) async => throw const SendFailure('unavailable');
}

class RejectQueueStore extends MemoryWorkStore {
  @override
  Future<void> write(
    String scope,
    String kind,
    String id,
    Map<String, dynamic> data,
  ) {
    if (kind == 'outbox') throw StateError('disk full');
    return super.write(scope, kind, id, data);
  }
}

void main() {
  testWidgets(
    'failed local queue save reports not saved and keeps editable answers',
    (tester) async {
      final repo = OfflineRepository(downloadStore: RejectQueueStore());
      final user = await repo.signIn(
        DemoAccounts.studentEmail,
        DemoAccounts.password,
      );
      final task = (await repo.fetchDownload('task-demo')).task;
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(repository: repo, user: user),
        ),
      );
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(HomeScreen))).push<void>(
        MaterialPageRoute(
          builder: (_) => QuizScreen(task: task, repository: repo),
        ),
      );
      await tester.pumpAndSettle();
      for (final q in task.material.questions) {
        await tester.scrollUntilVisible(find.text(q.options.first), 200);
        await tester.ensureVisible(find.text(q.options.first));
        await tester.tap(find.text(q.options.first));
        await tester.pumpAndSettle();
      }
      await tester.scrollUntilVisible(find.text('Submit answers'), 200);
      await tester.tap(find.text('Submit answers'));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Submission was not saved'), findsOneWidget);
      expect(find.text('Submit answers'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'outbox accessible during home network error and queued answers locked',
    (tester) async {
      final repo = OfflineRepository();
      final user = await repo.signIn(
        DemoAccounts.studentEmail,
        DemoAccounts.password,
      );
      // Obtain the demo assignment without the simulated cloud-list failure.
      final d = await repo.fetchDownload('task-demo');
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(repository: repo, user: user),
        ),
      );
      await tester.pumpAndSettle();
      final box = outboxFor(repo)!;
      await box.enqueue(
        d.task,
        List.filled(d.task.material.questions.length, 0),
        'one',
      );
      await tester.tap(find.text('Saved work'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Submissions'));
      await tester.pumpAndSettle();
      expect(find.text('Waiting to send'), findsWidgets);
      await tester.ensureVisible(find.text('Review'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Review'));
      await tester.pumpAndSettle();
      expect(find.text('Submit answers'), findsNothing);
      expect(find.byIcon(Icons.check), findsWidgets);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
