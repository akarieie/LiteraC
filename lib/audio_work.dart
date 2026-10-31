import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'domain.dart';
import 'local_work.dart';
import 'offline_models.dart';
import 'read_aloud_models.dart';
import 'recording_service.dart';

String audioUuid() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 15) | 64;
  b[8] = (b[8] & 63) | 128;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

class LocalAudioTake {
  const LocalAudioTake({
    required this.take,
    this.captureBegan = false,
    this.saved = false,
    this.submitted = false,
    this.hash,
    this.bytes = 0,
    this.durationMs = 0,
    this.sentSequence = 0,
    this.retries = 0,
    this.nextAt,
    this.errorCode,
  });
  final ReadAloudTake take;
  final bool captureBegan, saved, submitted;
  final String? hash, errorCode;
  final int bytes, durationMs, sentSequence, retries;
  final DateTime? nextAt;
  String get id => take.id;
  String get state => take.state;
  String get origin => take.origin;
  bool get unverified => take.unverified;
  RecordingReceipt? get receipt => take.receipt;
  bool get received => take.received;
  LocalAudioTake copyWith({
    ReadAloudTake? take,
    bool? captureBegan,
    bool? saved,
    bool? submitted,
    String? hash,
    int? bytes,
    int? durationMs,
    int? sentSequence,
    int? retries,
    DateTime? nextAt,
    String? errorCode,
    bool clearRetry = false,
  }) => LocalAudioTake(
    take: take ?? this.take,
    captureBegan: captureBegan ?? this.captureBegan,
    saved: saved ?? this.saved,
    submitted: submitted ?? this.submitted,
    hash: hash ?? this.hash,
    bytes: bytes ?? this.bytes,
    durationMs: durationMs ?? this.durationMs,
    sentSequence: sentSequence ?? this.sentSequence,
    retries: clearRetry ? 0 : retries ?? this.retries,
    nextAt: clearRetry ? null : nextAt ?? this.nextAt,
    errorCode: clearRetry ? null : errorCode ?? this.errorCode,
  );
  Map<String, dynamic> toJson() => {
    'take': take.toJson(),
    'captureBegan': captureBegan,
    'saved': saved,
    'submitted': submitted,
    'hash': hash,
    'bytes': bytes,
    'durationMs': durationMs,
    'sentSequence': sentSequence,
    'retries': retries,
    'nextAt': nextAt?.toIso8601String(),
    'errorCode': errorCode,
  };
  factory LocalAudioTake.fromJson(Map<String, dynamic> m) => LocalAudioTake(
    take: ReadAloudTake.fromJson(Map<String, dynamic>.from(m['take'] as Map)),
    captureBegan: m['captureBegan'] == true,
    saved: m['saved'] == true,
    submitted: m['submitted'] == true,
    hash: m['hash'] as String?,
    bytes: m['bytes'] as int? ?? 0,
    durationMs: m['durationMs'] as int? ?? 0,
    sentSequence: m['sentSequence'] as int? ?? 0,
    retries: m['retries'] as int? ?? 0,
    nextAt: DateTime.tryParse(m['nextAt'] as String? ?? ''),
    errorCode: m['errorCode'] as String?,
  );
}

class AudioAssignment {
  AudioAssignment({
    required this.task,
    this.takes = const [],
    this.requestId,
    this.requestAt,
    this.selectedTakeId,
    this.quizEligible = false,
    this.history,
  });
  final ReadingTask task;
  final List<LocalAudioTake> takes;
  final String? requestId, selectedTakeId;
  final DateTime? requestAt;
  final bool quizEligible;
  final ReadAloudHistory? history;
  AudioAssignment copyWith({
    List<LocalAudioTake>? takes,
    String? requestId,
    DateTime? requestAt,
    bool clearRequest = false,
    bool clearSelected = false,
    String? selectedTakeId,
    bool? quizEligible,
    ReadAloudHistory? history,
  }) => AudioAssignment(
    task: task,
    takes: takes ?? this.takes,
    requestId: clearRequest ? null : requestId ?? this.requestId,
    requestAt: clearRequest ? null : requestAt ?? this.requestAt,
    selectedTakeId: clearSelected
        ? null
        : selectedTakeId ?? this.selectedTakeId,
    quizEligible: quizEligible ?? this.quizEligible,
    history: history ?? this.history,
  );
  Map<String, dynamic> toJson() => {
    'schema': 1,
    'bundle': encodeDownload(
      OfflineDownload(task: task, savedAt: DateTime.now().toUtc()),
    ),
    'takes': takes.map((t) => t.toJson()).toList(),
    'requestId': requestId,
    'requestAt': requestAt?.toIso8601String(),
    'selectedTakeId': selectedTakeId,
    'quizEligible': quizEligible,
    'history': history?.toJson(),
  };
  factory AudioAssignment.fromJson(Map<String, dynamic> m) {
    if (m['schema'] != 1) throw const FormatException('Unreadable audio work');
    return AudioAssignment(
      task: decodeDownload(Map<String, dynamic>.from(m['bundle'] as Map)).task,
      takes: (m['takes'] as List)
          .map(
            (e) => LocalAudioTake.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList(),
      requestId: m['requestId'] as String?,
      requestAt: DateTime.tryParse(m['requestAt'] as String? ?? ''),
      selectedTakeId: m['selectedTakeId'] as String?,
      quizEligible: m['quizEligible'] == true,
      history: m['history'] == null
          ? null
          : ReadAloudHistory.fromJson(
              Map<String, dynamic>.from(m['history'] as Map),
            ),
    );
  }
}

/// Persistent app-private audio. Only explicit received-copy cleanup removes bytes.
/// Capture paths are derived exclusively from scoped IDs; external paths are never imported.
class AudioWork {
  AudioWork({required this.scope, Future<Directory> Function()? directory})
    : _directory = directory ?? _defaultDirectory {
    _metadata = FileWorkStore(directory: _directory).forAccount(scope);
  }
  final String scope;
  final Future<Directory> Function() _directory;
  late final WorkSession _metadata;
  static Future<Directory> _defaultDirectory() async => Directory(
    '${(await getApplicationSupportDirectory()).path}/read_aloud_v1',
  );
  String _hash(String value) => sha256.convert(utf8.encode(value)).toString();
  Future<Directory> _folder(String assignment) async {
    final d = Directory(
      '${(await _directory()).path}/${_hash(scope)}/audio/${_hash(assignment)}',
    );
    await d.create(recursive: true);
    return d;
  }

  void _validate(String id) {
    if (!RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    ).hasMatch(id)) {
      throw ArgumentError('Invalid take ID');
    }
  }

  Future<String> capturePath(String assignment, String id) async {
    _validate(id);
    return '${(await _folder(assignment)).path}/$id.capture.m4a';
  }

  Future<String> audioPath(String assignment, String id) async {
    _validate(id);
    return '${(await _folder(assignment)).path}/$id.m4a';
  }

  // A returning account must observe an older runtime's in-flight metadata write.
  // FileWorkStore serializes one instance; this also orders replacement instances.
  static final _metadataTails = <String, Future<void>>{};
  Future<T> _serialized<T>(Future<T> Function() action) {
    final result = (_metadataTails[scope] ?? Future<void>.value()).then(
      (_) => action(),
    );
    final tail = result.then<void>(
      (_) {},
      onError: (Object e, StackTrace stack) {},
    );
    _metadataTails[scope] = tail;
    unawaited(
      tail.then((_) {
        if (identical(_metadataTails[scope], tail)) {
          _metadataTails.remove(scope);
        }
      }),
    );
    return result;
  }

  Future<void> save(AudioAssignment item) {
    final snapshot = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(item.toJson())) as Map,
    );
    return _serialized(() => _metadata.write('audio', item.task.id, snapshot));
  }

  Future<AudioAssignment?> read(String id) => _serialized(() async {
    final m = await _metadata.read('audio', id);
    return m == null ? null : AudioAssignment.fromJson(m);
  });
  final _unreadableEntries = <String>[];
  List<String> get unreadableEntries => List.unmodifiable(_unreadableEntries);
  Future<List<AudioAssignment>> list() => _serialized(() async {
    _unreadableEntries.clear();
    final valid = <AudioAssignment>[];
    for (final row in await _metadata.list('audio')) {
      try {
        final a = AudioAssignment.fromJson(row.value);
        if (a.task.id != row.id) throw const FormatException();
        valid.add(a);
      } catch (_) {
        _unreadableEntries.add(row.id);
      }
    }
    return valid;
  });
  Future<bool> hasAudio(String assignment, String id) async =>
      File(await audioPath(assignment, id)).exists();
  Future<Uint8List> readBytes(String assignment, String id) async {
    final f = File(await audioPath(assignment, id));
    if (await f.length() > 2000000) {
      throw const RecordingFailure('file-too-large');
    }
    return f.readAsBytes();
  }

  Future<({String hash, int bytes})> finalize(
    String assignment,
    String id,
  ) async {
    final f = File(await capturePath(assignment, id));
    final target = File(await audioPath(assignment, id));
    if (await f.exists()) await f.rename(target.path);
    final n = await target.length();
    if (n == 0 || n > 2000000) {
      throw RecordingFailure(n > 2000000 ? 'file-too-large' : 'invalid-audio');
    }
    final raf = await target.open(mode: FileMode.append);
    await raf.flush();
    await raf.close();
    return (
      hash: sha256.convert(await target.readAsBytes()).toString(),
      bytes: n,
    );
  }

  Future<int> captureBytes(String assignment, String id) async {
    final f = File(await capturePath(assignment, id));
    return await f.exists() ? f.length() : 0;
  }

  Future<void> removeReceivedCopy(
    String assignment,
    LocalAudioTake take,
  ) async {
    if (!take.received) throw StateError('Receipt required');
    final f = File(await audioPath(assignment, take.id));
    if (await f.exists()) await f.delete();
  }

  Future<String> temporaryPlayback(Uint8List bytes) async {
    if (bytes.length > 2000000) {
      throw const RecordingFailure('invalid-response');
    }
    final d = Directory(
      '${(await _directory()).path}/${_hash(scope)}/playback',
    );
    await d.create(recursive: true);
    final f = File('${d.path}/${audioUuid()}.m4a');
    await f.writeAsBytes(bytes, flush: true);
    return f.path;
  }

  Future<void> removeTemporaryPlayback(String path) async {
    final folder = Directory(
      '${(await _directory()).path}/${_hash(scope)}/playback',
    );
    final name = File(path).uri.pathSegments.last;
    if (!name.endsWith('.m4a')) throw ArgumentError('Invalid playback file');
    _validate(name.substring(0, name.length - 4));
    if (File(path).absolute.path !=
        File('${folder.path}/$name').absolute.path) {
      throw ArgumentError('Playback path outside account');
    }
    final file = File(path);
    if (await file.exists()) await file.delete();
  }

  Future<void> clearTemporaryPlayback() async {
    final d = Directory(
      '${(await _directory()).path}/${_hash(scope)}/playback',
    );
    if (await d.exists()) await d.delete(recursive: true);
  }
}
