import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/auth.dart';
import 'package:reading_practice/demo_repository.dart';
import 'package:reading_practice/domain.dart';
import 'package:reading_practice/main.dart';
import 'package:reading_practice/signup_screen.dart';

class RegistrationRepository extends DemoRepository {
  int registrations = 0, completions = 0, signOuts = 0;
  String? name, email, password;
  UserRole? role;
  Object? failure;
  bool missingProfile = false;
  Completer<ReaderUser>? pending;
  @override
  bool get isDemo => false;
  @override
  Future<ReaderUser?> currentUser() async {
    if (missingProfile) {
      throw const AuthenticationFailure('account-not-provisioned');
    }
    return null;
  }

  @override
  Future<ReaderUser> signIn(String email, String password) async {
    if (missingProfile) {
      throw const AuthenticationFailure('account-not-provisioned');
    }
    return ReaderUser('new', 'Reader', UserRole.student);
  }

  @override
  Future<ReaderUser> signUp(
    String name,
    String email,
    String password,
    UserRole role,
  ) async {
    registrations++;
    this.name = name;
    this.email = email;
    this.password = password;
    this.role = role;
    if (failure != null) throw failure!;
    if (pending != null) return pending!.future;
    return ReaderUser('new', name, role);
  }

  @override
  Future<ReaderUser> completeProfile(String name, UserRole role) async {
    completions++;
    this.name = name;
    this.role = role;
    missingProfile = false;
    return ReaderUser('new', name, role);
  }

  @override
  Future<void> signOut() async {
    signOuts++;
  }
}

Future<void> open(WidgetTester tester, RegistrationRepository repo) async {
  await tester.pumpWidget(ReadingApp(repository: repo));
  await tester.pumpAndSettle();
  if (find.byKey(const Key('welcome-continue')).evaluate().isNotEmpty) {
    await tester.tap(find.byKey(const Key('welcome-continue')));
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(find.text('Create an account'));
  await tester.tap(find.text('Create an account'));
  await tester.pumpAndSettle();
}

Future<void> fill(WidgetTester tester, {bool teacher = false}) async {
  await tester.enterText(
    find.byKey(const Key('signup-name')),
    '  New Reader  ',
  );
  if (teacher) {
    await tester.tap(find.byKey(const Key('signup-role')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Teacher').last);
    await tester.pumpAndSettle();
  }
  await tester.enterText(
    find.byKey(const Key('signup-email')),
    'reader@example.com',
  );
  await tester.enterText(
    find.byKey(const Key('signup-password')),
    'Reading123!',
  );
  await tester.enterText(
    find.byKey(const Key('signup-confirm')),
    'Reading123!',
  );
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('student registration routes to student workspace', (
    tester,
  ) async {
    final repo = RegistrationRepository();
    await open(tester, repo);
    await fill(tester);
    expect(repo.registrations, 1);
    expect(repo.name, 'New Reader');
    expect(repo.email, 'reader@example.com');
    expect(repo.password, 'Reading123!');
    expect(repo.role, UserRole.student);
    expect(find.text('For New Reader'), findsOneWidget);
  });
  testWidgets('teacher selection routes to teacher workspace', (tester) async {
    final repo = RegistrationRepository();
    await open(tester, repo);
    await fill(tester, teacher: true);
    expect(repo.role, UserRole.teacher);
    expect(find.text('Teacher'), findsOneWidget);
  });
  testWidgets('registration validates name, email, password and confirmation', (
    tester,
  ) async {
    final repo = RegistrationRepository();
    await open(tester, repo);
    await tester.ensureVisible(
      find.widgetWithText(FilledButton, 'Create account'),
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
    await tester.pumpAndSettle();
    expect(repo.registrations, 0);
    await tester.enterText(find.byKey(const Key('signup-name')), 'Name');
    await tester.enterText(find.byKey(const Key('signup-email')), 'bad-email');
    await tester.enterText(find.byKey(const Key('signup-password')), 'short');
    await tester.enterText(
      find.byKey(const Key('signup-confirm')),
      'different',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    expect(find.text('Use at least 8 characters.'), findsOneWidget);
    expect(find.text('Passwords must match.'), findsOneWidget);
    expect(repo.registrations, 0);
  });
  testWidgets(
    'duplicate email shows an actionable error without opening a workspace',
    (tester) async {
      final repo = RegistrationRepository()
        ..failure = const AuthenticationFailure('email-already-in-use');
      await open(tester, repo);
      await fill(tester);
      expect(
        find.text('This email already has an account. Sign in instead.'),
        findsOneWidget,
      );
      expect(find.byType(SignUpScreen), findsOneWidget);
    },
  );
  testWidgets('unfinished Auth signup retries only profile creation', (
    tester,
  ) async {
    final repo = RegistrationRepository()
      ..failure = const AuthenticationFailure('profile-incomplete');
    await open(tester, repo);
    await fill(tester, teacher: true);
    expect(find.text('Finish profile'), findsOneWidget);
    expect(find.byKey(const Key('signup-password')), findsNothing);
    await tester.ensureVisible(find.text('Finish setup'));
    await tester.tap(find.text('Finish setup'));
    await tester.pumpAndSettle();
    expect(repo.registrations, 1);
    expect(repo.completions, 1);
    expect(repo.role, UserRole.teacher);
    expect(find.text('Teacher'), findsOneWidget);
  });
  testWidgets(
    'startup restores an authenticated account with a missing profile into setup',
    (tester) async {
      final repo = RegistrationRepository()..missingProfile = true;
      await tester.pumpWidget(ReadingApp(repository: repo));
      await tester.pumpAndSettle();
      if (find.byKey(const Key('welcome-continue')).evaluate().isNotEmpty) {
        await tester.tap(find.byKey(const Key('welcome-continue')));
        await tester.pumpAndSettle();
      }
      expect(find.text('Finish profile'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('signup-name')), 'Recovered');
      await tester.tap(find.text('Finish setup'));
      await tester.pumpAndSettle();
      expect(repo.completions, 1);
      expect(repo.registrations, 0);
      expect(find.text('For Recovered'), findsOneWidget);
    },
  );
  testWidgets('canceling unfinished setup signs out and returns to login', (
    tester,
  ) async {
    final repo = RegistrationRepository()..missingProfile = true;
    await tester.pumpWidget(ReadingApp(repository: repo));
    await tester.pumpAndSettle();
    if (find.byKey(const Key('welcome-continue')).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(const Key('welcome-continue')));
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(find.text('Back to sign in'));
    await tester.tap(find.text('Back to sign in'));
    await tester.pumpAndSettle();
    expect(repo.signOuts, 1);
    expect(find.byKey(const Key('login-email')), findsOneWidget);
  });
  testWidgets('registration is disabled in demo mode', (tester) async {
    await tester.pumpWidget(ReadingApp(repository: DemoRepository()));
    await tester.pumpAndSettle();
    if (find.byKey(const Key('welcome-continue')).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(const Key('welcome-continue')));
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(find.text('Create an account'));
    await tester.tap(find.text('Create an account'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Create account'),
          )
          .onPressed,
      isNull,
    );
  });
  test(
    'registration validators reject whitespace names and permit strong passwords',
    () {
      expect(validateDisplayName('   '), isNotNull);
      expect(validateRegistrationPassword('Reading123!'), isNull);
    },
  );
  testWidgets(
    'duplicate taps do not create another account while signup is pending',
    (tester) async {
      final repo = RegistrationRepository()..pending = Completer<ReaderUser>();
      await open(tester, repo);
      await fill(tester);
      expect(repo.registrations, 1);
      final button = find.widgetWithText(FilledButton, 'Saving your account…');
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
      expect(repo.registrations, 1);
      repo.pending!.complete(
        const ReaderUser('new', 'New Reader', UserRole.student),
      );
      await tester.pumpAndSettle();
      expect(find.text('For New Reader'), findsOneWidget);
    },
  );
  testWidgets('sign-in to an unfinished account opens profile setup', (
    tester,
  ) async {
    final repo = RegistrationRepository();
    await tester.pumpWidget(ReadingApp(repository: repo));
    await tester.pumpAndSettle();
    if (find.byKey(const Key('welcome-continue')).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(const Key('welcome-continue')));
      await tester.pumpAndSettle();
    }
    repo.missingProfile = true;
    await tester.enterText(
      find.byKey(const Key('login-email')),
      'reader@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('login-password')),
      'Reading123!',
    );
    await tester.ensureVisible(find.text('Sign in'));
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Finish profile'), findsOneWidget);
    expect(repo.registrations, 0);
  });
}
