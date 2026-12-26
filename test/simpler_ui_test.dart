import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/auth.dart';
import 'package:reading_practice/demo_repository.dart';
import 'package:reading_practice/domain.dart';
import 'package:reading_practice/design.dart';
import 'package:reading_practice/screens.dart';

class OfflineHomeRepository extends DemoRepository {
  @override
  Future<List<ReadingTask>> tasks() async => throw StateError('offline');
}

class ClassRequestRepository extends DemoRepository {
  final approvals = <String>[];
  @override
  Future<List<Map<String, String>>> joinRequests() async => [
    {'classId': 'class-demo', 'studentId': 'new-student', 'name': 'Taylor'},
    {'classId': 'other-class', 'studentId': 'other-student', 'name': 'Morgan'},
  ];
  @override
  Future<void> approveJoin(String classId, String studentId) async {
    approvals.add('$classId/$studentId');
  }
}

void main() {
  testWidgets(
    'saved tab labels retain their full width at enlarged text size',
    (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = DemoRepository();
      final user = await repo.signIn(
        DemoAccounts.studentEmail,
        DemoAccounts.password,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: readingTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(2)),
            child: child!,
          ),
          home: HomeScreen(repository: repo, user: user),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Saved work'));
      await tester.pumpAndSettle();
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.widgetWithText(Tab, 'Submissions'),
          matching: find.byType(RichText),
        ),
      );
      expect(
        paragraph.size.width,
        greaterThanOrEqualTo(
          paragraph.getMaxIntrinsicWidth(double.infinity) - .1,
        ),
      );
      await tester.ensureVisible(find.text('Submissions'));
      await tester.tap(find.text('Submissions'));
      await tester.pumpAndSettle();
      expect(find.text('Sync now'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('class approval shows and acts only on that class requests', (
    tester,
  ) async {
    final repo = ClassRequestRepository();
    final user = await repo.signIn(
      DemoAccounts.teacherEmail,
      DemoAccounts.password,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: readingTheme(),
        home: HomeScreen(repository: repo, user: user),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Grade 7 • Reading circle'));
    await tester.pumpAndSettle();
    expect(find.text('Taylor'), findsOneWidget);
    expect(find.text('Morgan'), findsNothing);
    await tester.ensureVisible(find.text('Approve'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    expect(repo.approvals, ['class-demo/new-student']);
    await tester.pumpWidget(const SizedBox());
  });
  for (final teacher in [false, true]) {
    testWidgets(
      '${teacher ? 'teacher' : 'student'} navigation fits narrow phones with enlarged text',
      (tester) async {
        tester.view.physicalSize = const Size(320, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final repo = DemoRepository();
        final user = await repo.signIn(
          teacher ? DemoAccounts.teacherEmail : DemoAccounts.studentEmail,
          DemoAccounts.password,
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: readingTheme(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(2)),
              child: child!,
            ),
            home: HomeScreen(repository: repo, user: user),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (teacher) {
          await tester.tap(find.text('Materials').last);
          await tester.pumpAndSettle();
        } else {
          await tester.tap(find.text('Saved work').last);
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('Submissions'));
          await tester.tap(find.text('Submissions'));
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('class assignment keeps the selected class', (tester) async {
    final repo = DemoRepository();
    final user = await repo.signIn(
      DemoAccounts.teacherEmail,
      DemoAccounts.password,
    );
    final before = (await repo.tasks()).length;
    await tester.pumpWidget(
      MaterialApp(
        theme: readingTheme(),
        home: HomeScreen(repository: repo, user: user),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Grade 7 • Reading circle'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Assign reading'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('A headline worth checking'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('A headline worth checking'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Assign reading'));
    await tester.pumpAndSettle();
    expect((await repo.tasks()).length, before + 1);
    expect((await repo.tasks()).last.classId, 'class-demo');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'saved downloads and submissions remain reachable during cloud error',
    (tester) async {
      final repo = OfflineHomeRepository();
      final user = await repo.signIn(
        DemoAccounts.studentEmail,
        DemoAccounts.password,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: readingTheme(),
          home: HomeScreen(repository: repo, user: user),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Saved work'));
      await tester.pumpAndSettle();
      expect(find.text('Downloads'), findsOneWidget);
      await tester.ensureVisible(find.text('Submissions'));
      await tester.tap(find.text('Submissions'));
      await tester.pumpAndSettle();
      expect(find.text('Sync now'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(await repo.currentUser(), isNotNull);
      expect(find.text('Try again'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('workspace groups actions into account and activity menu', (
    tester,
  ) async {
    final repo = DemoRepository();
    final user = await repo.signIn(
      DemoAccounts.studentEmail,
      DemoAccounts.password,
    );
    final task = (await repo.tasks()).first;
    await tester.pumpWidget(
      MaterialApp(
        theme: readingTheme(),
        home: HomeScreen(repository: repo, user: user),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Log out'), findsNothing);
    expect(find.byTooltip('Account'), findsOneWidget);
    await tester.tap(find.byKey(Key('task-actions-${task.id}')).first);
    await tester.pumpAndSettle();
    expect(find.text('Save offline'), findsOneWidget);
    await tester.tap(find.text('Save offline'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Saved work'));
    await tester.pumpAndSettle();
    expect(find.text('Saved offline'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('teacher has classes materials students and class options', (
    tester,
  ) async {
    final repo = DemoRepository();
    final user = await repo.signIn(
      DemoAccounts.teacherEmail,
      DemoAccounts.password,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: readingTheme(),
        home: HomeScreen(repository: repo, user: user),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(NavigationDestination), findsNWidgets(3));
    expect(find.text('Create class'), findsOneWidget);
    await tester.tap(find.text('Grade 7 • Reading circle'));
    await tester.pumpAndSettle();
    expect(find.text('READ710'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Materials'));
    await tester.pumpAndSettle();
    expect(find.text('New'), findsOneWidget);
    await tester.tap(find.text('Students'));
    await tester.pumpAndSettle();
    expect(find.text('Alex'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
