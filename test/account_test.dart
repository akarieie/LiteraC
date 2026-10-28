import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/auth.dart';
import 'package:reading_practice/demo_repository.dart';
import 'package:reading_practice/domain.dart';
import 'package:reading_practice/main.dart';
import 'package:reading_practice/account_screen.dart';

class AccountRepository extends DemoRepository {
  int signOutCalls = 0, resetCalls = 0;
  bool failLogout = false, failSave = false;
  String? resetEmail;
  @override
  bool get isDemo => false;
  @override
  Future<void> signOut() async {
    signOutCalls++;
    if (failLogout) {
      throw StateError('offline');
    }
    await super.signOut();
  }

  @override
  Future<ReaderUser> updateDisplayName(String name) async {
    if (failSave) {
      throw StateError('offline');
    }
    return super.updateDisplayName(name);
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    resetCalls++;
    resetEmail = email;
  }
}

Future<void> signedIn(WidgetTester tester, AccountRepository repo) async {
  await repo.signIn(DemoAccounts.studentEmail, DemoAccounts.password);
  await tester.pumpWidget(ReadingApp(repository: repo));
  await tester.pumpAndSettle();
}

Future<void> reveal(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    160,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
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
  testWidgets(
    'workspace has no back arrow; system Back returns to Home without signing out',
    (tester) async {
      final repo = AccountRepository();
      await signedIn(tester, repo);
      expect(find.byType(BackButton), findsNothing);
      await tester.tap(find.text('Reading'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Hello, Alex.'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(await repo.currentUser(), isNotNull);
      expect(repo.signOutCalls, 0);
      expect(find.text('Hello, Alex.'), findsOneWidget);
    },
  );
  testWidgets(
    'cancel logout preserves session; explicit confirmation signs out',
    (tester) async {
      final repo = AccountRepository();
      await signedIn(tester, repo);
      await openAccountLogout(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stay signed in'));
      await tester.pumpAndSettle();
      expect(repo.signOutCalls, 0);
      expect(await repo.currentUser(), isNotNull);
      await openAccountLogout(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
      await tester.pumpAndSettle();
      expect(repo.signOutCalls, 1);
      expect(await repo.currentUser(), isNull);
      expect(find.byKey(const Key('login-email')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Hello, Alex.'), findsNothing);
    },
  );
  testWidgets('failed logout leaves the authenticated workspace usable', (
    tester,
  ) async {
    final repo = AccountRepository()..failLogout = true;
    await signedIn(tester, repo);
    await openAccountLogout(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
    await tester.pumpAndSettle();
    expect(find.text('Could not log out. Please try again.'), findsOneWidget);
    expect(await repo.currentUser(), isNotNull);
    await tester.tap(find.text('Reading'));
    await tester.pumpAndSettle();
    expect(find.text('Hello, Alex.'), findsOneWidget);
  });
  testWidgets(
    'profile edit updates account and dashboard; account Back keeps session',
    (tester) async {
      final repo = AccountRepository();
      await signedIn(tester, repo);
      await tester.tap(find.byTooltip('Account'));
      await tester.pumpAndSettle();
      expect(find.text(DemoAccounts.studentEmail), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('account-name')),
        '  New name  ',
      );
      await reveal(tester, find.text('Save changes'));
      await reveal(tester, find.text('Save changes'));
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(find.text('Your profile has been updated.'), findsOneWidget);
      expect((await repo.currentUser())!.name, 'New name');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Hello, New name.'), findsOneWidget);
      expect(repo.signOutCalls, 0);
    },
  );
  testWidgets(
    'profile errors keep previous values and blank names are rejected',
    (tester) async {
      final repo = AccountRepository()..failSave = true;
      await signedIn(tester, repo);
      await tester.tap(find.byTooltip('Account'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('account-name')), '  ');
      await reveal(tester, find.text('Save changes'));
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(find.text('Enter your name.'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('account-name')), 'New name');
      await reveal(tester, find.text('Save changes'));
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Could not save your profile. Check your connection and try again.',
        ),
        findsOneWidget,
      );
      expect((await repo.currentUser())!.name, 'Alex');
    },
  );
  testWidgets(
    'password reset targets signed-in email and requires confirmation',
    (tester) async {
      final repo = AccountRepository();
      await signedIn(tester, repo);
      await tester.tap(find.byTooltip('Account'));
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Reset password'));
      await tester.tap(find.text('Reset password'));
      await tester.pumpAndSettle();
      expect(repo.resetCalls, 0);
      await tester.tap(find.text('Send instructions'));
      await tester.pumpAndSettle();
      expect(repo.resetCalls, 1);
      expect(repo.resetEmail, DemoAccounts.studentEmail);
      expect(
        find.textContaining('instructions will arrive shortly'),
        findsOneWidget,
      );
    },
  );
  testWidgets('account logout returns to sign-in through the explicit action', (
    tester,
  ) async {
    final repo = AccountRepository();
    await signedIn(tester, repo);
    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
    final logout = find.widgetWithText(OutlinedButton, 'Log out');
    await reveal(tester, logout);
    await tester.tap(logout);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
    await tester.pumpAndSettle();
    expect(find.byType(AccountScreen), findsNothing);
    expect(repo.signOutCalls, 1);
    expect(find.byKey(const Key('login-email')), findsOneWidget);
  });
}
