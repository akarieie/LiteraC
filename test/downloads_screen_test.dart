import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/auth.dart';
import 'package:reading_practice/demo_repository.dart';
import 'package:reading_practice/domain.dart';
import 'package:reading_practice/downloads_screen.dart';
import 'package:reading_practice/local_work.dart';
import 'package:reading_practice/screens.dart';

class DisconnectedRepository extends DemoRepository {
  DisconnectedRepository({super.downloadStore, super.workStore});
  @override
  Future<List<ReadingTask>> tasks() async => throw StateError('offline');
  @override
  Future<OfflineDownload> fetchDownload(String id) async =>
      throw StateError('offline');
}

class PendingDownloadRepository extends DemoRepository {
  @override
  Future<ReadingResult> submit(
    ReadingTask task,
    List<int> answers,
    String submissionId,
  ) async {
    throw const SubmissionPending();
  }
}

Future<void> revealText(WidgetTester tester, String label) async {
  await tester.scrollUntilVisible(
    find.text(label),
    250,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(find.text(label).first);
  await tester.pumpAndSettle();
}

void main() {
  for (final pending in [false, true]) {
    testWidgets(
      'received ${pending ? "pending receipt" : "result"} updates an existing download',
      (tester) async {
        final repository = pending
            ? PendingDownloadRepository()
            : DemoRepository();
        final user = await repository.signIn(
          DemoAccounts.studentEmail,
          DemoAccounts.password,
        );
        final task = (await repository.tasks()).first;
        await libraryFor(
          repository,
          user,
        ).save(await repository.fetchDownload(task.id));
        await tester.pumpWidget(
          MaterialApp(
            home: DownloadsScreen(repository: repository, user: user),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Read'));
        await tester.pumpAndSettle();
        await revealText(tester, 'Start quiz');
        await tester.tap(find.text('Start quiz'));
        await tester.pumpAndSettle();
        for (final q in task.material.questions) {
          await revealText(tester, q.options.first);
          await tester.tap(find.text(q.options.first).first);
          await tester.pumpAndSettle();
        }
        await revealText(tester, 'Submit answers');
        await tester.tap(find.text('Submit answers'));
        await tester.pumpAndSettle();
        if (pending) {
          await tester.tap(find.text('Done'));
        } else {
          await tester.pageBack();
        }
        await tester.pumpAndSettle();
        final saved = await libraryFor(repository, user).open(task.id);
        expect(saved.task.submitted, isTrue);
        expect(saved.result != null, !pending);
        if (!pending) expect(find.text('View result'), findsOneWidget);
      },
    );
  }

  testWidgets('submitted download still exposes all questions read-only', (
    tester,
  ) async {
    final repository = DemoRepository();
    final user = await repository.signIn(
      DemoAccounts.studentEmail,
      DemoAccounts.password,
    );
    final task = (await repository.tasks()).first;
    await repository.submit(
      task,
      List.filled(task.material.questions.length, 0),
      'first-result',
    );
    await libraryFor(
      repository,
      user,
    ).save(await repository.fetchDownload(task.id));
    await tester.pumpWidget(
      MaterialApp(
        home: DownloadsScreen(repository: repository, user: user),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Download options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Read passage'));
    await tester.pumpAndSettle();
    await revealText(tester, 'Review questions');
    await tester.tap(find.text('Review questions'));
    await tester.pumpAndSettle();
    expect(
      find.text('1. ${task.material.questions.first.prompt}'),
      findsOneWidget,
    );
    expect(find.text('Submit answers'), findsNothing);
    final option = tester.widget<OutlinedButton>(
      find.widgetWithText(
        OutlinedButton,
        task.material.questions.first.options.first,
      ),
    );
    expect(option.onPressed, isNull);
  });

  testWidgets(
    'downloads open without cloud access and removal preserves drafts',
    (tester) async {
      final files = MemoryWorkStore();
      final drafts = MemoryWorkStore();
      final online = DemoRepository(downloadStore: files, workStore: drafts);
      final user = await online.signIn(
        DemoAccounts.studentEmail,
        DemoAccounts.password,
      );
      final task = (await online.tasks()).first;
      final bundle = await online.fetchDownload(task.id);
      await libraryFor(online, user).save(bundle);
      await online.localWork!.write('quiz', task.id, {
        'answers': [0],
      });
      await online.signOut();
      final offline = DisconnectedRepository(
        downloadStore: files,
        workStore: drafts,
      );
      await offline.signIn(DemoAccounts.studentEmail, DemoAccounts.password);
      await tester.pumpWidget(
        MaterialApp(
          home: DownloadsScreen(repository: offline, user: user),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(task.material.title), findsOneWidget);
      await tester.tap(find.text('Read'));
      await tester.pumpAndSettle();
      expect(find.byType(ReadingScreen), findsOneWidget);
      expect(find.text(task.material.passage), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Download options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove download'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove download'));
      await tester.pumpAndSettle();
      expect(await libraryFor(offline, user).list(), isEmpty);
      expect((await offline.localWork!.read('quiz', task.id))!['answers'], [0]);
    },
  );

  testWidgets(
    'downloads action stays accessible when home cloud refresh fails',
    (tester) async {
      final repository = DisconnectedRepository();
      final user = await repository.signIn(
        DemoAccounts.studentEmail,
        DemoAccounts.password,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(repository: repository, user: user),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Could not load your data. Check the connection and try again.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Saved work'));
      await tester.pumpAndSettle();
      expect(find.byType(DownloadsScreen), findsOneWidget);
    },
  );

  testWidgets('failed refresh keeps downloaded activity visible', (
    tester,
  ) async {
    final files = MemoryWorkStore();
    final online = DemoRepository(downloadStore: files);
    final user = await online.signIn(
      DemoAccounts.studentEmail,
      DemoAccounts.password,
    );
    final task = (await online.tasks()).first;
    await libraryFor(online, user).save(await online.fetchDownload(task.id));
    final offline = DisconnectedRepository(downloadStore: files);
    await offline.signIn(DemoAccounts.studentEmail, DemoAccounts.password);
    await tester.pumpWidget(
      MaterialApp(
        home: DownloadsScreen(repository: offline, user: user),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Download options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Refresh'));
    await tester.pumpAndSettle();
    expect(find.text(task.material.title), findsOneWidget);
    expect((await libraryFor(offline, user).open(task.id)).task.id, task.id);
  });
}
