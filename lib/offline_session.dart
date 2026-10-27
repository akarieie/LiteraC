import 'auth.dart';
import 'domain.dart';
import 'offline_models.dart';

class ProfileLoad {
  const ProfileLoad(this.profile, this.fromCache);
  final OfflineProfile profile;
  final bool fromCache;
}

/// Only an explicitly classified network failure can unlock a cached profile.
Future<ProfileLoad> resolveOfflineProfile({
  required String uid,
  required Future<ReaderUser> Function() verifyOnline,
  required Future<Map<String, dynamic>?> Function() readCached,
  required Future<void> Function(Map<String, dynamic>) writeCached,
  required bool Function() isCurrentSession,
}) async {
  ReaderUser user;
  try {
    user = await verifyOnline();
  } on AuthenticationFailure catch (e) {
    if (!offlineNetworkFailure(e.code) || !isCurrentSession()) rethrow;
    final data = await readCached();
    if (data == null || !isCurrentSession()) rethrow;
    return ProfileLoad(decodeOfflineProfile(data, uid), true);
  }
  if (!isCurrentSession() || user.id != uid) {
    throw const AuthenticationFailure('invalid-credential');
  }
  final profile = OfflineProfile(user, DateTime.now());
  try {
    await writeCached(encodeOfflineProfile(user, profile.verifiedAt));
  } catch (_) {
    // An unavailable disk must not invalidate a verified online session.
  }
  if (!isCurrentSession()) {
    throw const AuthenticationFailure('invalid-credential');
  }
  return ProfileLoad(profile, false);
}
