import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:reading_practice/read_aloud_api.dart';
import 'package:reading_practice/recording_service.dart';

void main() {
  test(
    'JSON actions use Firebase token and explicit assignment; files preserve take receipt',
    () async {
      final requests = <http.Request>[];
      const take = '00000000-0000-4000-8000-000000000001';
      final service = RecordingService(
        projectUrl: 'https://project.supabase.co',
        publishableKey: 'public',
        currentUid: () => 'student',
        tokenForUser: (_) async => 'fresh',
        transport: MockClient((request) async {
          requests.add(request);
          if (request.url.queryParameters['action'] == 'upload') {
            return http.Response(
              jsonEncode({
                'id': 'r',
                'assignmentId': 'a',
                'takeId': take,
                'state': 'accepted',
                'bytes': 3,
                'durationMs': 1000,
                'acceptedAt': '2026-10-28T00:00:00Z',
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'id': take,
              'ordinal': 1,
              'origin': 'online',
              'state': 'authorized',
              'superseded': false,
              'sequence': 0,
              'events': [],
            }),
            200,
          );
        }),
      );
      final api = GatewayReadAloudApi(service);
      await api.start(userId: 'student', assignmentId: 'a', requestId: take);
      expect(requests.single.headers['content-type'], 'application/json');
      expect(requests.single.headers['Authorization'], 'Bearer fresh');
      expect(jsonDecode(requests.single.body)['requestId'], take);
      final receipt = await api.upload(
        userId: 'student',
        assignmentId: 'a',
        takeId: take,
        bytes: Uint8List.fromList([1, 2, 3]),
      );
      expect(requests.last.url.queryParameters['take'], take);
      expect(receipt.takeId, take);
      expect(
        RecordingReceipt.fromJson(receipt.toJson()).acceptedAt,
        receipt.acceptedAt,
      );
    },
  );
  test(
    'missing recording claim remains an account-unavailable failure',
    () async {
      final service = RecordingService(
        projectUrl: 'https://project.supabase.co',
        publishableKey: 'public',
        currentUid: () => 'student',
        tokenForUser: (_) async => 'token',
        transport: MockClient(
          (_) async => http.Response('{"code":"recording-auth-required"}', 401),
        ),
      );
      await expectLater(
        GatewayReadAloudApi(
          service,
        ).history(userId: 'student', assignmentId: 'a'),
        throwsA(
          isA<RecordingFailure>().having(
            (e) => e.code,
            'code',
            'recording-auth-required',
          ),
        ),
      );
    },
  );
  test(
    'legacy status and private download omit take query and keep teacher token',
    () async {
      final requests = <http.Request>[];
      final api = GatewayReadAloudApi(
        RecordingService(
          projectUrl: 'https://project.supabase.co',
          publishableKey: 'public',
          currentUid: () => 'teacher',
          tokenForUser: (_) async => 'teacher-token',
          transport: MockClient((request) async {
            requests.add(request);
            if (request.url.queryParameters['action'] == 'download') {
              return http.Response.bytes(
                [1, 2, 3],
                200,
                headers: {'content-type': 'audio/mp4'},
              );
            }
            return http.Response(
              jsonEncode({
                'id': 'legacy',
                'assignmentId': 'old',
                'state': 'accepted',
                'bytes': 3,
                'durationMs': 1000,
                'acceptedAt': '2026-10-28T00:00:00Z',
              }),
              200,
            );
          }),
        ),
      );
      final receipt = await api.statusLegacy(
        userId: 'teacher',
        assignmentId: 'old',
      );
      expect(receipt?.acceptedAt, isNotNull);
      expect(receipt?.takeId, isNull);
      expect(await api.downloadLegacy(userId: 'teacher', assignmentId: 'old'), [
        1,
        2,
        3,
      ]);
      expect(
        requests.every((r) => !r.url.queryParameters.containsKey('take')),
        isTrue,
      );
      expect(
        requests.every(
          (r) => r.headers['Authorization'] == 'Bearer teacher-token',
        ),
        isTrue,
      );
    },
  );
}
