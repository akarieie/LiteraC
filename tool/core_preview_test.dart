import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/auth.dart';
import 'package:reading_practice/screens.dart';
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
          key: const ValueKey('teacher'),
          theme: ThemeData(
            useMaterial3: true,
            scaffoldBackgroundColor: const Color(0xFFF7F8F4),
            inputDecorationTheme: const InputDecorationTheme(
              border: OutlineInputBorder(),
            ),
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF205B52),
            ),
          ),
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

    await tester.tap(find.text('Materials'));
    await tester.pumpAndSettle();
    await capture('teacher-materials');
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
          key: const ValueKey('student'),
          theme: ThemeData(
            useMaterial3: true,
            scaffoldBackgroundColor: const Color(0xFFF7F8F4),
            inputDecorationTheme: const InputDecorationTheme(
              border: OutlineInputBorder(),
            ),
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF205B52),
            ),
          ),
          home: HomeScreen(repository: repo, user: student),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reading'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'To do'));
    await tester.pumpAndSettle();
    await capture('student-tasks');
    await tester.tap(find.text('Progress'));
    await tester.pumpAndSettle();
    await capture('student-progress');
  });
}
