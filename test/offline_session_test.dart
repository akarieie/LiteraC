import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/auth.dart';
import 'package:reading_practice/domain.dart';
import 'package:reading_practice/offline_models.dart';
import 'package:reading_practice/offline_session.dart';

void main() {
  const user = ReaderUser('student', 'Alex', UserRole.student);
  final verifiedAt = DateTime.utc(2026, 10, 26);

  test(
    'network failure restores only the matching verified cached profile',
    () async {
      final loaded = await resolveOfflineProfile(
        uid: user.id,
        verifyOnline: () async =>
            throw const AuthenticationFailure('unavailable'),
        readCached: () async => encodeOfflineProfile(user, verifiedAt),
        writeCached: (_) async =>
            fail('Network fallback must not mark the profile newly verified'),
        isCurrentSession: () => true,
      );
      expect(loaded.fromCache, isTrue);
      expect(loaded.profile.verifiedAt, verifiedAt);
      expect(loaded.profile.user.id, 'student');
    },
  );

  test('permission denial never reads or unlocks a cached profile', () async {
    await expectLater(
      resolveOfflineProfile(
        uid: user.id,
        verifyOnline: () async =>
            throw const AuthenticationFailure('permission-denied'),
        readCached: () async {
          fail('Permission failure must not fall back');
        },
        writeCached: (_) async {},
        isCurrentSession: () => true,
      ),
      throwsA(isA<AuthenticationFailure>()),
    );
  });

  test(
    'signing out while a profile read is pending prevents offline restore',
    () async {
      final pending = Completer<ReaderUser>();
      var signedIn = true;
      final result = resolveOfflineProfile(
        uid: user.id,
        verifyOnline: () => pending.future,
        readCached: () async => encodeOfflineProfile(user, verifiedAt),
        writeCached: (_) async {},
        isCurrentSession: () => signedIn,
      );
      signedIn = false;
      final assertion = expectLater(
        result,
        throwsA(isA<AuthenticationFailure>()),
      );
      pending.completeError(const AuthenticationFailure('unavailable'));
      await assertion;
    },
  );

  test('verified online login works even when disk caching fails', () async {
    final loaded = await resolveOfflineProfile(
      uid: user.id,
      verifyOnline: () async => user,
      readCached: () async => null,
      writeCached: (_) async => throw StateError('disk full'),
      isCurrentSession: () => true,
    );
    expect(loaded.fromCache, isFalse);
    expect(loaded.profile.user.name, 'Alex');
  });
}
