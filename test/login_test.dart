import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/auth.dart';
import 'package:reading_practice/demo_repository.dart';
import 'package:reading_practice/domain.dart';
import 'package:reading_practice/main.dart';

class RecordingRepository extends DemoRepository {
  int signInCalls = 0, resetCalls = 0;
  String? receivedEmail, receivedPassword;
  Object? signInFailure, resetFailure;
  Completer<ReaderUser>? pendingSignIn;
  @override
  bool get isDemo => false;
  @override
  Future<ReaderUser> signIn(String email, String password) async {
    signInCalls++;
    receivedEmail = email;
    receivedPassword = password;
    if (signInFailure != null) throw signInFailure!;
    if (pendingSignIn != null) return pendingSignIn!.future;
    return super.signIn(email, password);
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    resetCalls++;
    receivedEmail = email;
    if (resetFailure != null) throw resetFailure!;
  }
}

Future<void> openLogin(WidgetTester tester, ReadingRepository repo) async {
  await tester.pumpWidget(ReadingApp(repository: repo));
  await tester.pumpAndSettle();
  if (find.byKey(const Key('welcome-continue')).evaluate().isNotEmpty) {
    await tester.tap(find.byKey(const Key('welcome-continue')));
    await tester.pumpAndSettle();
  }
}

Future<void> enterLogin(
  WidgetTester tester,
  String email,
  String password,
) async {
  await tester.enterText(find.byKey(const Key('login-email')), email);
  await tester.enterText(find.byKey(const Key('login-password')), password);
  await tester.ensureVisible(find.text('Sign in'));
  await tester.ensureVisible(find.text('Sign in'));
  await tester.tap(find.text('Sign in'));
}

Future<void> openAccountLogout(WidgetTester tester) async {
  if (find.byTooltip('Account').evaluate().isNotEmpty) {
    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
  }
  await tester.scrollUntilVisible(
    find.widgetWithText(OutlinedButton, 'Log out'),
    180,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.tap(find.widgetWithText(OutlinedButton, 'Log out'));
  await tester.pumpAndSettle();
}

void main() {
  test('demo credentials are checked, including teacher access', () async {
    final repo = DemoRepository();
    await expectLater(
      repo.signIn('anyone@example.com', DemoAccounts.password),
      throwsA(isA<AuthenticationFailure>()),
    );
    await expectLater(
      repo.signIn(DemoAccounts.teacherEmail, 'wrong'),
      throwsA(isA<AuthenticationFailure>()),
    );
    expect(await repo.currentUser(), isNull);
    expect(
      (await repo.signIn(
        DemoAccounts.teacherEmail,
        DemoAccounts.password,
      )).role,
      UserRole.teacher,
    );
  });
  testWidgets('empty and malformed input never calls authentication', (
    tester,
  ) async {
    final repo = RecordingRepository();
    await openLogin(tester, repo);
    await tester.ensureVisible(find.text('Sign in'));
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your email address.'), findsOneWidget);
    expect(find.text('Enter your password.'), findsOneWidget);
    await enterLogin(tester, 'not-an-email', 'some-password');
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    expect(repo.signInCalls, 0);
  });
  testWidgets('password visibility can be toggled', (tester) async {
    await openLogin(tester, DemoRepository());
    final editable = find.descendant(
      of: find.byKey(const Key('login-password')),
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(editable).obscureText, isTrue);
    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(tester.widget<EditableText>(editable).obscureText, isFalse);
    await tester.tap(find.byTooltip('Hide password'));
    await tester.pump();
    expect(tester.widget<EditableText>(editable).obscureText, isTrue);
  });
  testWidgets(
    'sample account buttons fill the form and teacher login routes correctly',
    (tester) async {
      await openLogin(tester, DemoRepository());
      await tester.ensureVisible(find.text('Fill teacher account'));
      await tester.tap(find.text('Fill teacher account'));
      await tester.pump();
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('login-email')))
            .controller!
            .text,
        DemoAccounts.teacherEmail,
      );
      await tester.ensureVisible(find.text('Sign in'));
      await tester.ensureVisible(find.text('Sign in'));
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
      expect(find.text('Teacher'), findsOneWidget);
      await openAccountLogout(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('login-password')))
            .controller!
            .text,
        isEmpty,
      );
      expect(find.text('Your student or teacher workspace'), findsOneWidget);
    },
  );
  testWidgets('invalid credentials show a safe error without navigating', (
    tester,
  ) async {
    final repo = RecordingRepository()
      ..signInFailure = const AuthenticationFailure('invalid-credential');
    await openLogin(tester, repo);
    await enterLogin(tester, ' student@readingcircle.demo ', 'bad-password');
    await tester.pumpAndSettle();
    expect(
      find.text('The email or password is incorrect. Please try again.'),
      findsOneWidget,
    );
    expect(repo.receivedEmail, DemoAccounts.studentEmail);
    expect(find.text('For Alex'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Sign in'))
          .onPressed,
      isNotNull,
    );
  });
  testWidgets(
    'pending sign-in disables repeat submissions and recovers from network failure',
    (tester) async {
      final pending = Completer<ReaderUser>();
      final repo = RecordingRepository()..pendingSignIn = pending;
      await openLogin(tester, repo);
      await enterLogin(
        tester,
        DemoAccounts.studentEmail,
        DemoAccounts.password,
      );
      await tester.pump();
      expect(find.text('Signing in…'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Signing in…'),
            )
            .onPressed,
        isNull,
      );
      expect(repo.signInCalls, 1);
      pending.completeError(
        const AuthenticationFailure('network-request-failed'),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Could not connect. Check your internet connection and try again.',
        ),
        findsOneWidget,
      );
      expect(find.text('Sign in'), findsOneWidget);
    },
  );
  testWidgets('restores an existing session using its account role', (
    tester,
  ) async {
    final repo = DemoRepository();
    await repo.signIn(DemoAccounts.studentEmail, DemoAccounts.password);
    await openLogin(tester, repo);
    expect(find.text('For Alex'), findsOneWidget);
    await openAccountLogout(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
    await tester.pumpAndSettle();
    expect(await repo.currentUser(), isNull);
  });
  testWidgets('demo reset clearly states no emails are sent', (tester) async {
    await openLogin(tester, DemoRepository());
    await tester.ensureVisible(find.text('Forgot password?'));
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Password reset emails are not sent in demo mode. Use the sample password shown on the sign-in screen.',
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Send reset instructions'),
          )
          .onPressed,
      isNull,
    );
  });
  testWidgets('reset validates email and confirms neutrally through repository', (
    tester,
  ) async {
    final repo = RecordingRepository();
    await openLogin(tester, repo);
    await tester.ensureVisible(find.text('Forgot password?'));
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Send reset instructions'));
    await tester.tap(find.text('Send reset instructions'));
    await tester.pumpAndSettle();
    expect(repo.resetCalls, 0);
    await tester.enterText(
      find.byKey(const Key('reset-email')),
      ' student@readingcircle.demo ',
    );
    await tester.ensureVisible(find.text('Send reset instructions'));
    await tester.tap(find.text('Send reset instructions'));
    await tester.pumpAndSettle();
    expect(repo.resetCalls, 1);
    expect(repo.receivedEmail, DemoAccounts.studentEmail);
    expect(find.text('Check your inbox'), findsOneWidget);
    expect(
      find.text(
        'If an account exists for this email, you will receive password reset instructions. Check your spam folder too.',
      ),
      findsOneWidget,
    );
  });
  testWidgets('reset failure offers retry without claiming an email was sent', (
    tester,
  ) async {
    final repo = RecordingRepository()
      ..resetFailure = const AuthenticationFailure('too-many-requests');
    await openLogin(tester, repo);
    await tester.ensureVisible(find.text('Forgot password?'));
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('reset-email')),
      DemoAccounts.studentEmail,
    );
    await tester.ensureVisible(find.text('Send reset instructions'));
    await tester.tap(find.text('Send reset instructions'));
    await tester.pumpAndSettle();
    expect(
      find.text('Too many attempts. Please wait a while and try again.'),
      findsOneWidget,
    );
    expect(find.text('Check your inbox'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Send reset instructions'),
          )
          .onPressed,
      isNotNull,
    );
  });
}
