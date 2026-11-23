import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/auth.dart';
import 'package:reading_practice/screens.dart';
import 'package:reading_practice/design.dart';
import 'package:reading_practice/downloads_screen.dart';
import '../test/core_fixture.dart';

void main() {
  testWidgets('render core screens with sample completed activities', (
    tester,
  ) async {
    final root = Platform.environment['FLUTTER_ROOT'];
    if (root == null) {
      throw StateError('Set FLUTTER_ROOT to render core previews.');
    }
    await tester.runAsync(() async {
      for (final family in ['Roboto', 'Ahem']) {
        final font = FontLoader(family);
        font.addFont(
          Future.value(
            ByteData.sublistView(
              await File(
                '$root/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
              ).readAsBytes(),
            ),
          ),
        );
        await font.load();
      }
      final icons = FontLoader('MaterialIcons');
      icons.addFont(
        Future.value(
          ByteData.sublistView(
            await File(
              '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
            ).readAsBytes(),
          ),
        ),
      );
      await icons.load();
    });
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = await makeProgressDemo();
    await repo.assign(
      'news-v1',
      'class-demo',
      studentId: 'student-demo',
      dueAt: DateTime.now().add(const Duration(days: 7)),
    );
    final teacher = (await repo.currentUser())!;
    final boundary = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          key: const ValueKey('teacher'),
          theme: readingTheme(),
          home: HomeScreen(repository: repo, user: teacher),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> capture(String name) async {
      expect(tester.takeException(), isNull);
      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await render.toImage(pixelRatio: 1);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final file = File('build/core-previews/$name.png');
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }

    await tester.runAsync(
      () => precacheImage(
        const AssetImage('assets/branding/logo.png'),
        tester.element(find.byType(HomeScreen)),
      ),
    );
    await tester.pumpAndSettle();
    await capture('teacher-overview');
    await tester.tap(find.text('Materials'));
    await tester.pumpAndSettle();
    await capture('teacher-materials');
    await tester.tap(find.widgetWithText(FilledButton, 'New'));
    await tester.pumpAndSettle();
    await capture('material-editor');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Students'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alex'));
    await tester.pumpAndSettle();
    await capture('teacher-suggestion');
    await tester.ensureVisible(find.text('Review suggested practice'));
    await tester.tap(find.text('Review suggested practice'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Assign this material'), 300);
    await tester.ensureVisible(find.text('Assign this material'));
    await tester.tap(find.text('Assign this material'));
    await tester.pumpAndSettle();
    await capture('assign-to-student');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await repo.signOut();
    final student = await repo.signIn(
      DemoAccounts.studentEmail,
      DemoAccounts.password,
    );
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          key: const ValueKey('student'),
          theme: readingTheme(),
          home: HomeScreen(repository: repo, user: student),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await capture('student-home');
    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
    await capture('account');
    await tester.ensureVisible(find.widgetWithText(OutlinedButton, 'Log out'));
    await tester.tap(find.widgetWithText(OutlinedButton, 'Log out'));
    await tester.pumpAndSettle();
    await capture('logout-confirmation');
    await tester.tap(find.text('Stay signed in'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(320, 640);
    await tester.pumpAndSettle();
    await capture('compact-student-home');
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reading'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Filter activities'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'To do'),
    );
    await tester.pumpAndSettle();
    await capture('student-tasks');
    await tester.tap(find.widgetWithText(FilledButton, 'Read').first);
    await tester.pumpAndSettle();
    await capture('reading');
    await tester.scrollUntilVisible(find.text('Start quiz'), 300);
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Start quiz'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start quiz'));
    await tester.pumpAndSettle();
    expect(find.byType(QuizScreen), findsOneWidget);
    await capture('quiz');
    await tester.tap(find.byType(OutlinedButton).first);
    await tester.pumpAndSettle();
    await capture('quiz-selected');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    final task = (await repo.tasks()).firstWhere(
      (t) => t.material.id == 'news-v1',
    );
    await libraryFor(repo, student).save(await repo.fetchDownload(task.id));
    await tester.tap(find.text('Saved work'));
    await tester.pumpAndSettle();
    await capture('saved-downloads');
    await tester.tap(find.text('Submissions'));
    await tester.pumpAndSettle();
    await capture('saved-submissions');
    await tester.tap(find.text('Progress'));
    await tester.pumpAndSettle();
    await capture('student-progress');
    await tester.tap(find.text('Reading'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Filter activities'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'Completed'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'View result').first);
    await tester.pumpAndSettle();
    expect(find.byType(ResultScreen), findsOneWidget);
    await capture('result');
  });
}
