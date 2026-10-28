import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/recording_bootstrap.dart';
import 'package:reading_practice/recording_service.dart';

void main() {
  test(
    'missing config does not initialize audio; setup failure leaves reading available',
    () async {
      var calls = 0;
      Future<RecordingService> failing() async {
        calls++;
        throw StateError('unavailable');
      }

      expect(
        await initializeOptionalRecordings(
          url: '',
          key: '',
          initialize: failing,
        ),
        isNull,
      );
      expect(
        await initializeOptionalRecordings(
          url: 'http://invalid',
          key: 'public',
          initialize: failing,
        ),
        isNull,
      );
      expect(calls, 0);
      expect(
        await initializeOptionalRecordings(
          url: 'https://project.supabase.co',
          key: 'public',
          initialize: failing,
        ),
        isNull,
      );
      expect(calls, 1);
    },
  );
}
