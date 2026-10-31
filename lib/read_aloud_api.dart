import 'dart:typed_data';
import 'read_aloud_models.dart';
import 'recording_service.dart';

abstract interface class ReadAloudApi {
  Future<ReadAloudHistory> history({
    required String userId,
    required String assignmentId,
  });
  Future<ReadAloudTake> start({
    required String userId,
    required String assignmentId,
    required String requestId,
    DateTime? deviceStartedAt,
  });
  Future<ReadAloudHistory> syncOffline({
    required String userId,
    required String assignmentId,
    required List<ReadAloudTake> takes,
  });
  Future<ReadAloudHistory> transition({
    required String userId,
    required String assignmentId,
    required String takeId,
    required ReadAloudEvent event,
  });
  Future<ReadAloudHistory> grantRetry({
    required String userId,
    required String assignmentId,
    required String requestId,
  });
  Future<ReadAloudHistory> review({
    required String userId,
    required String assignmentId,
    required String takeId,
    required String feedback,
  });
  Future<RecordingReceipt> upload({
    required String userId,
    required String assignmentId,
    required String takeId,
    required Uint8List bytes,
  });
  Future<Uint8List> download({
    required String userId,
    required String assignmentId,
    required String takeId,
  });
}

/// Legacy files have no take identity. Never manufacture one to download them.
abstract interface class LegacyReadAloudApi {
  Future<RecordingReceipt?> statusLegacy({
    required String userId,
    required String assignmentId,
  });
  Future<Uint8List> downloadLegacy({
    required String userId,
    required String assignmentId,
  });
}

class GatewayReadAloudApi implements ReadAloudApi, LegacyReadAloudApi {
  GatewayReadAloudApi(this.service) : _requests = service;
  GatewayReadAloudApi._runtime(this.service)
    : _requests = service.retainingTransport();
  final RecordingService service;
  final RecordingService _requests;

  /// Only runtime-managed operations retain raw uncertain transport. Direct
  /// teacher operations continue to use the bounded public service.
  GatewayReadAloudApi retainingTransport() =>
      GatewayReadAloudApi._runtime(service);
  Future<ReadAloudHistory> _history(
    String action,
    String user,
    String assignment, [
    Map<String, dynamic>? body,
  ]) async {
    final h = ReadAloudHistory.fromJson(
      await (action == 'grant-retry' || action == 'review'
              ? service
              : _requests)
          .jsonAction(
            action: action,
            userId: user,
            assignmentId: assignment,
            body: body,
          ),
    );
    if (h.assignmentId != assignment) {
      throw const RecordingFailure('invalid-response');
    }
    return h;
  }

  @override
  Future<ReadAloudHistory> history({
    required String userId,
    required String assignmentId,
  }) => _history('takes', userId, assignmentId);
  @override
  Future<ReadAloudTake> start({
    required String userId,
    required String assignmentId,
    required String requestId,
    DateTime? deviceStartedAt,
  }) async => ReadAloudTake.fromJson(
    await _requests.jsonAction(
      action: 'start',
      userId: userId,
      assignmentId: assignmentId,
      body: {
        'requestId': requestId,
        'deviceStartedAt': deviceStartedAt?.toIso8601String(),
      },
    ),
  );
  @override
  Future<ReadAloudHistory> syncOffline({
    required String userId,
    required String assignmentId,
    required List<ReadAloudTake> takes,
  }) => _history('sync-takes', userId, assignmentId, {
    'takes': takes
        .map(
          (t) => {
            'id': t.id,
            'deviceStartedAt': t.deviceStartedAt?.toIso8601String(),
            'events': t.events.map((e) => e.toJson()).toList(),
          },
        )
        .toList(),
  });
  @override
  Future<ReadAloudHistory> transition({
    required String userId,
    required String assignmentId,
    required String takeId,
    required ReadAloudEvent event,
  }) => _history('transition', userId, assignmentId, {
    'takeId': takeId,
    ...event.toJson(),
  });
  @override
  Future<ReadAloudHistory> grantRetry({
    required String userId,
    required String assignmentId,
    required String requestId,
  }) => _history('grant-retry', userId, assignmentId, {'requestId': requestId});
  @override
  Future<ReadAloudHistory> review({
    required String userId,
    required String assignmentId,
    required String takeId,
    required String feedback,
  }) => _history('review', userId, assignmentId, {
    'takeId': takeId,
    'feedback': feedback,
  });
  @override
  Future<RecordingReceipt> upload({
    required String userId,
    required String assignmentId,
    required String takeId,
    required Uint8List bytes,
  }) => _requests.upload(
    userId: userId,
    assignmentId: assignmentId,
    takeId: takeId,
    bytes: bytes,
  );
  @override
  Future<RecordingReceipt?> statusLegacy({
    required String userId,
    required String assignmentId,
  }) => _requests.status(userId: userId, assignmentId: assignmentId);

  @override
  Future<Uint8List> downloadLegacy({
    required String userId,
    required String assignmentId,
  }) => _requests.download(userId: userId, assignmentId: assignmentId);

  @override
  Future<Uint8List> download({
    required String userId,
    required String assignmentId,
    required String takeId,
  }) => _requests.download(
    userId: userId,
    assignmentId: assignmentId,
    takeId: takeId,
  );
}
