import 'package:firebase_auth/firebase_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'recording_service.dart';

Future<RecordingService?> initializeOptionalRecordings({
  required String url,
  required String key,
  required Future<RecordingService> Function() initialize,
}) async {
  final uri = Uri.tryParse(url);
  if (key.isEmpty || uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
    return null;
  }
  try {
    return await initialize();
  } catch (_) {
    return null;
  }
}

Future<RecordingService?> initializeRecordings(FirebaseAuth auth) async {
  const url = String.fromEnvironment('SUPABASE_URL');
  const key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  return initializeOptionalRecordings(
    url: url,
    key: key,
    initialize: () async {
      // Third-party accessToken mode skips Supabase session recovery. Firebase
      // continues to own authentication and its offline session persistence.
      await Supabase.initialize(
        url: url,
        publishableKey: key,
        accessToken: () async => auth.currentUser?.getIdToken(),
        debug: false,
      );
      return RecordingService(
        projectUrl: url,
        publishableKey: key,
        currentUid: () => auth.currentUser?.uid,
        tokenForUser: (uid) async {
          final user = auth.currentUser;
          if (user?.uid != uid) return null;
          return user!.getIdToken();
        },
      );
    },
  );
}
