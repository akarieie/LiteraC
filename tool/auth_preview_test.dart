// Run with FLUTTER_ROOT set; generates sample-only UI review images in CI.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/auth.dart';
import 'package:reading_practice/demo_repository.dart';
import 'package:reading_practice/main.dart';

// Sample repository renders the connected form layout without any cloud calls.
class AuthPreviewRepository extends DemoRepository {
  @override
  bool get isDemo => false;
}

void main() {
  testWidgets('render login, errors, reset, and a compact layout', (
    tester,
  ) async {
    final root = Platform.environment['FLUTTER_ROOT'];
    if (root == null) {
      throw StateError('Set FLUTTER_ROOT to render auth previews.');
    }
    await tester.runAsync(() async {
      for (final family in ['Roboto', 'Ahem']) {
        final loader = FontLoader(family);
        final bytes = await File(
          '$root/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
        ).readAsBytes();
        loader.addFont(Future.value(ByteData.sublistView(bytes)));
        await loader.load();
      }
      final icons = FontLoader('MaterialIcons');
      final bytes = await File(
        '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      ).readAsBytes();
      icons.addFont(Future.value(ByteData.sublistView(bytes)));
      await icons.load();
    });
    debugDisableShadows = false;
    try {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: ReadingApp(repository: AuthPreviewRepository()),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> capture(String name) async {
        expect(tester.takeException(), isNull);
        final render =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await render.toImage(pixelRatio: 1);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final output = File('build/auth-previews/$name.png');
          await output.parent.create(recursive: true);
          await output.writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      await tester.runAsync(
        () => precacheImage(
          const AssetImage('assets/branding/logo.png'),
          boundary.currentContext!,
        ),
      );
      await tester.pumpAndSettle();
      await capture('welcome');
      tester.view.physicalSize = const Size(430, 932);
      tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
      addTearDown(tester.view.resetPadding);
      await tester.pumpAndSettle();
      await capture('phone-welcome');
      tester.view.physicalSize = const Size(390, 844);
      tester.view.padding = const FakeViewPadding();
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const Key('welcome-swipe')),
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      await capture('login');
      await tester.enterText(
        find.byKey(const Key('login-email')),
        DemoAccounts.studentEmail,
      );
      await tester.enterText(
        find.byKey(const Key('login-password')),
        'incorrect',
      );
      await tester.ensureVisible(find.text('Sign in'));
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
      await capture('login-error');
      await tester.ensureVisible(find.text('Forgot password?'));
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();
      await capture('password-reset');
      await tester.pageBack();
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(320, 640);
      await tester.pumpAndSettle();
      await capture('compact-login');
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Create an account'));
      await tester.tap(find.text('Create an account'));
      await tester.pumpAndSettle();
      await capture('signup-student');
      await tester.tap(find.byKey(const Key('signup-role')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Teacher').last);
      await tester.pumpAndSettle();
      await capture('signup-teacher');
      tester.view.physicalSize = const Size(320, 640);
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.widgetWithText(FilledButton, 'Create account'),
      );
      await capture('compact-signup');
    } finally {
      debugDisableShadows = true;
    }
  });
}
