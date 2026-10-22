import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/demo_repository.dart';
import 'package:reading_practice/main.dart';

void main() {
  testWidgets('starts with the logo and reveals login after an upward swipe', (
    tester,
  ) async {
    await tester.pumpWidget(ReadingApp(repository: DemoRepository()));
    await tester.pumpAndSettle();
    expect(find.text('LiteraC'), findsOneWidget);
    expect(find.byKey(const Key('login-email')), findsNothing);
    await tester.drag(
      find.byKey(const Key('welcome-swipe')),
      const Offset(0, -180),
    );
    await tester.pumpAndSettle();
    expect(find.text('LOG IN'), findsOneWidget);
    expect(find.byKey(const Key('login-email')), findsOneWidget);
    await tester.ensureVisible(find.text('Create an account'));
    await tester.tap(find.text('Create an account'));
    await tester.pumpAndSettle();
    expect(find.text('SIGN UP'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('LOG IN'), findsOneWidget);
  });

  testWidgets(
    'tap alternative and forms work on a compact screen with large text and keyboard',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: ReadingApp(repository: DemoRepository()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('welcome-continue')));
      await tester.tap(find.byKey(const Key('welcome-continue')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('login-email')),
        'reader@example.com',
      );
      await tester.enterText(find.byKey(const Key('login-password')), 'secret');
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Sign in'));
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Create an account'));
      await tester.tap(find.text('Create an account'));
      await tester.pumpAndSettle();
      debugDumpRenderTree();
      await tester.ensureVisible(find.byKey(const Key('signup-confirm')));
      expect(find.byKey(const Key('signup-confirm')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
