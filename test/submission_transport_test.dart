import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/submission_transport.dart';
import 'package:reading_practice/submission_outbox.dart';
import 'offline_library_test.dart' show download;

void main() {
  test('server accepts only matching immutable activity and owner', () {
    final item = OutboxEntry.create(
      download().task,
      [0],
      'local',
      DateTime.utc(2026),
    );
    expect(() => verifyQueuedActivity(item, download().task), returnsNormally);
    expect(
      () => verifyQueuedActivity(item, download(passage: 'changed').task),
      throwsA(isA<SendFailure>()),
    );
  });
  test('existing answers reconcile but differing answers remain conflict', () {
    expect(() => verifyAcceptedAnswers([0], [0]), returnsNormally);
    expect(() => verifyAcceptedAnswers([0], [1]), throwsA(isA<SendFailure>()));
    expect(() => verifyAcceptedAnswers([0], null), throwsA(isA<SendFailure>()));
  });
}
