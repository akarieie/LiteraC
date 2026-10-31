import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;

abstract interface class RecordingProvider {
  RecordingService? get recordings;
}

class RecordingFailure implements Exception {
  const RecordingFailure(this.code);
  final String code;
}

class RecordingReceipt {
  const RecordingReceipt({
    required this.id,
    required this.assignmentId,
    required this.state,
    required this.bytes,
    required this.durationMs,
    this.takeId,
    this.acceptedAt,
    this.expiresAt,
    this.expiringSoon = false,
    this.storageUsage = 'normal',
    this.egressUsage = 'normal',
  });
  final String id, assignmentId, state;
  final String? takeId;
  final int bytes, durationMs;
  final DateTime? acceptedAt, expiresAt;
  final bool expiringSoon;
  final String storageUsage, egressUsage;
  Map<String, dynamic> toJson() => {
    'id': id,
    'assignmentId': assignmentId,
    if (takeId != null) 'takeId': takeId,
    'state': state,
    'bytes': bytes,
    'durationMs': durationMs,
    'acceptedAt': acceptedAt?.toIso8601String(),
    'expiresAt': expiresAt?.toIso8601String(),
    'expiringSoon': expiringSoon,
    'usage': {'storage': storageUsage, 'egress': egressUsage},
  };
  factory RecordingReceipt.fromJson(Map<String, dynamic> data) =>
      RecordingReceipt(
        id: data['id'] as String,
        takeId: data['takeId'] as String?,
        assignmentId: data['assignmentId'] as String,
        state: data['state'] as String,
        bytes: data['bytes'] as int,
        durationMs: data['durationMs'] as int,
        acceptedAt: DateTime.tryParse(data['acceptedAt'] as String? ?? ''),
        expiresAt: DateTime.tryParse(data['expiresAt'] as String? ?? ''),
        expiringSoon: data['expiringSoon'] == true,
        storageUsage:
            (data['usage'] as Map?)?['storage'] as String? ?? 'normal',
        egressUsage: (data['usage'] as Map?)?['egress'] as String? ?? 'normal',
      );
}

/// No stored Firebase token or second sign-in. Every operation is tied to the
/// user who initiated it; callers must retain unsent bytes until a receipt.
class RecordingService {
  RecordingService({
    required String projectUrl,
    required String publishableKey,
    required String? Function() currentUid,
    required Future<String?> Function(String uid) tokenForUser,
    http.Client? transport,
    this.requestTimeout = const Duration(seconds: 45),
  }) : _endpoint = Uri.parse(
         projectUrl,
       ).resolve('/functions/v1/recording-gateway'),
       _key = publishableKey,
       _currentUid = currentUid,
       _tokenForUser = tokenForUser,
       _transport = transport ?? http.Client();
  RecordingService._retainingTransport(RecordingService original)
    : _endpoint = original._endpoint,
      _key = original._key,
      _currentUid = original._currentUid,
      _tokenForUser = original._tokenForUser,
      _transport = original._transport,
      requestTimeout = null;

  /// Runtime-only view. Its caller must retain the unresolved future until the
  /// actual transport settles and apply a separate presentation deadline.
  RecordingService retainingTransport() =>
      RecordingService._retainingTransport(this);
  final Duration? requestTimeout;
  final Uri _endpoint;
  final String _key;
  final String? Function() _currentUid;
  final Future<String?> Function(String uid) _tokenForUser;
  final http.Client _transport;

  Future<RecordingReceipt?> status({
    required String userId,
    required String assignmentId,
    String? takeId,
  }) async {
    final response = await _request(
      'status',
      userId,
      assignmentId,
      takeId: takeId,
    );
    if (response.statusCode == 404) return null;
    return _receipt(response, assignmentId);
  }

  Future<RecordingReceipt> upload({
    required String userId,
    required String assignmentId,
    required Uint8List bytes,
    String? takeId,
  }) async {
    if (bytes.isEmpty || bytes.length > 2000000) {
      throw const RecordingFailure('invalid-audio');
    }
    return _receipt(
      await _request(
        'upload',
        userId,
        assignmentId,
        bytes: bytes,
        takeId: takeId,
      ),
      assignmentId,
    );
  }

  Future<Uint8List> download({
    required String userId,
    required String assignmentId,
    String? takeId,
  }) async {
    final response = await _request(
      'download',
      userId,
      assignmentId,
      takeId: takeId,
    );
    _check(response);
    if (response.bodyBytes.length > 2000000 ||
        response.headers['content-type']?.split(';').first != 'audio/mp4') {
      throw const RecordingFailure('invalid-response');
    }
    return response.bodyBytes;
  }

  Future<http.Response> _request(
    String action,
    String uid,
    String assignment, {
    Uint8List? bytes,
    String? takeId,
    Map<String, dynamic>? json,
  }) {
    final pending = _send(
      action,
      uid,
      assignment,
      bytes: bytes,
      takeId: takeId,
      json: json,
    );
    final deadline = requestTimeout;
    return deadline == null
        ? pending
        : pending.timeout(
            deadline,
            onTimeout: () => throw const RecordingFailure('timeout'),
          );
  }

  Future<http.Response> _send(
    String action,
    String uid,
    String assignment, {
    Uint8List? bytes,
    String? takeId,
    Map<String, dynamic>? json,
  }) async {
    if (_currentUid() != uid) throw const RecordingFailure('account-changed');
    if (!RegExp(r'^[A-Za-z0-9_-]{1,1500}$').hasMatch(assignment)) {
      throw const RecordingFailure('invalid-assignment');
    }
    try {
      final token = await _tokenForUser(uid);
      if (_currentUid() != uid) throw const RecordingFailure('account-changed');
      if (token == null || token.isEmpty) {
        throw const RecordingFailure('recording-auth-required');
      }
      final uri = _endpoint.replace(
        queryParameters: {
          'action': action,
          'assignment': assignment,
          'take': ?takeId,
        },
      );
      final headers = {
        'Authorization': 'Bearer $token',
        'apikey': _key,
        if (bytes != null) 'content-type': 'audio/mp4',
        if (json != null) 'content-type': 'application/json',
      };
      final response = await ((action == 'status' || action == 'takes')
          ? _transport.get(uri, headers: headers)
          : _transport.post(
              uri,
              headers: headers,
              body: json == null ? bytes : jsonEncode(json),
            ));
      if (_currentUid() != uid) throw const RecordingFailure('account-changed');
      return response;
    } on RecordingFailure {
      rethrow;
    } on TimeoutException {
      throw const RecordingFailure('timeout');
    } catch (_) {
      throw const RecordingFailure('recording-service-unavailable');
    }
  }

  void _check(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) return;
    String code = 'recording-service-unavailable';
    try {
      final value = jsonDecode(response.body);
      if (value is Map && value['code'] is String) {
        code = value['code'] as String;
      }
    } catch (_) {
      /* Provider errors may be plain text. */
    }
    throw RecordingFailure(code);
  }

  RecordingReceipt _receipt(http.Response response, String assignment) {
    _check(response);
    try {
      final receipt = RecordingReceipt.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
      if (receipt.assignmentId != assignment) throw const FormatException();
      return receipt;
    } catch (_) {
      throw const RecordingFailure('invalid-response');
    }
  }

  Future<Map<String, dynamic>> jsonAction({
    required String action,
    required String userId,
    required String assignmentId,
    Map<String, dynamic>? body,
  }) async {
    final response = await _request(action, userId, assignmentId, json: body);
    _check(response);
    try {
      return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
    } catch (_) {
      throw const RecordingFailure('invalid-response');
    }
  }

  void close() => _transport.close();
}
