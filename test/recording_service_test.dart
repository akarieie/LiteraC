import 'dart:typed_data';
import 'dart:async';
import 'package:reading_practice/read_aloud_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:reading_practice/recording_service.dart';

void main() {
  test('public legacy and direct teacher operations have a deadline', () async {
    final pending = <Completer<http.Response>>[];
    final service = RecordingService(
      projectUrl: 'https://project.supabase.co',
      publishableKey: 'public',
      currentUid: () => 'student',
      tokenForUser: (_) async => 'token',
      requestTimeout: const Duration(milliseconds: 5),
      transport: MockClient((_) {
        final request = Completer<http.Response>();
        pending.add(request);
        return request.future;
      }),
    );
    final api = GatewayReadAloudApi(service);
    final operations = [
      () => service.status(userId: 'student', assignmentId: 'activity'),
      () => service.upload(
        userId: 'student',
        assignmentId: 'activity',
        bytes: Uint8List.fromList([1]),
      ),
      () => service.download(userId: 'student', assignmentId: 'activity'),
      () => api.grantRetry(
        userId: 'student',
        assignmentId: 'activity',
        requestId: 'request',
      ),
      () => api.review(
        userId: 'student',
        assignmentId: 'activity',
        takeId: 'take',
        feedback: '',
      ),
    ];
    try {
      for (final operation in operations) {
        await expectLater(
          operation().timeout(const Duration(milliseconds: 100)),
          throwsA(
            isA<RecordingFailure>().having((e) => e.code, 'code', 'timeout'),
          ),
        );
      }
    } finally {
      for (final request in pending) {
        request.complete(http.Response('{}', 503));
      }
      await Future<void>.delayed(Duration.zero);
      service.close();
    }
  });
  test(
    'uses a fresh account token and configured gateway for each request',
    () async {
      var token = 'first';
      final requests = <http.Request>[];
      final service = RecordingService(
        projectUrl: 'https://project.supabase.co',
        publishableKey: 'sb_publishable_public',
        currentUid: () => 'student',
        tokenForUser: (_) async => token,
        transport: MockClient((request) async {
          requests.add(request);
          return http.Response(
            '{"id":"receipt","assignmentId":"activity","state":"accepted","bytes":12,"durationMs":30000,"acceptedAt":"2026-10-28T00:00:00Z","expiresAt":"2026-11-27T00:00:00Z","expiringSoon":false,"usage":{"storage":"warning","egress":"normal"}}',
            200,
          );
        }),
      );
      final receipt = await service.status(
        userId: 'student',
        assignmentId: 'activity',
      );
      expect(receipt!.state, 'accepted');
      expect(receipt.storageUsage, 'warning');
      token = 'second';
      await service.status(userId: 'student', assignmentId: 'activity');
      expect(requests.first.headers['Authorization'], 'Bearer first');
      expect(requests.last.headers['Authorization'], 'Bearer second');
      expect(requests.last.headers['apikey'], 'sb_publishable_public');
      expect(requests.last.url.path, '/functions/v1/recording-gateway');
      expect(requests.last.url.queryParameters['assignment'], 'activity');
    },
  );
  test(
    'does not send with wrong account and discards results after account switch',
    () async {
      String? uid = 'student';
      var requests = 0;
      final service = RecordingService(
        projectUrl: 'https://project.supabase.co',
        publishableKey: 'sb_publishable_public',
        currentUid: () => uid,
        tokenForUser: (_) async => 'token',
        transport: MockClient((request) async {
          requests++;
          uid = 'other';
          return http.Response('{}', 200);
        }),
      );
      await expectLater(
        service.status(userId: 'other', assignmentId: 'activity'),
        throwsA(isA<RecordingFailure>()),
      );
      expect(requests, 0);
      await expectLater(
        service.status(userId: 'student', assignmentId: 'activity'),
        throwsA(isA<RecordingFailure>()),
      );
      expect(requests, 1);
    },
  );
  test(
    'missing recording is distinct from quota failure; upload is bounded locally',
    () async {
      var status = 404;
      var requests = 0;
      final service = RecordingService(
        projectUrl: 'https://project.supabase.co',
        publishableKey: 'sb_publishable_public',
        currentUid: () => 'student',
        tokenForUser: (_) async => 'token',
        transport: MockClient((_) async {
          requests++;
          return http.Response('{"code":"storage-limit"}', status);
        }),
      );
      expect(
        await service.status(userId: 'student', assignmentId: 'activity'),
        isNull,
      );
      status = 429;
      await expectLater(
        service.status(userId: 'student', assignmentId: 'activity'),
        throwsA(
          isA<RecordingFailure>().having(
            (e) => e.code,
            'code',
            'storage-limit',
          ),
        ),
      );
      await expectLater(
        service.upload(
          userId: 'student',
          assignmentId: 'activity',
          bytes: Uint8List(2000001),
        ),
        throwsA(isA<RecordingFailure>()),
      );
      expect(requests, 2);
    },
  );
}
