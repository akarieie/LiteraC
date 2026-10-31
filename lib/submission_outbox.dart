import 'dart:async';
import 'package:flutter/foundation.dart';
import 'domain.dart';
import 'local_work.dart';
import 'offline_models.dart';

class SendReceipt {
  const SendReceipt({this.result});
  final ReadingResult? result;
}

class SendFailure implements Exception {
  const SendFailure(this.code, {this.serverStatus});
  final String? serverStatus;
  final String code;
}

class OutboxEntry {
  const OutboxEntry({
    required this.bundle,
    required this.answers,
    required this.localId,
    required this.completedAt,
    this.status = 'waiting',
    this.retries = 0,
    this.nextAt,
    this.detail = '',
    this.failureCode = '',
    this.receivedAt,
  });
  factory OutboxEntry.create(
    ReadingTask task,
    List<int> answers,
    String id,
    DateTime now,
  ) => OutboxEntry(
    bundle: OfflineDownload(task: task, savedAt: now),
    answers: List.unmodifiable(answers),
    localId: id,
    completedAt: now,
  );
  final OfflineDownload bundle;
  final List<int> answers;
  final String localId, status, detail, failureCode;
  final DateTime completedAt;
  final DateTime? nextAt, receivedAt;
  final int retries;
  String get id => bundle.task.id;
  String get label => switch (status) {
    'accepted' => 'Awaiting grading',
    'graded' => 'Graded',
    'blocked' => 'Needs attention',
    _ => 'Waiting to send',
  };
  bool get received => status == 'accepted' || status == 'graded';
  Map<String, dynamic> toMap() => {
    'schema': 1,
    'bundle': encodeDownload(bundle),
    'answers': answers,
    'localId': localId,
    'completedAtMs': completedAt.millisecondsSinceEpoch,
    'status': status,
    'retries': retries,
    'nextAtMs': nextAt?.millisecondsSinceEpoch,
    'receivedAtMs': receivedAt?.millisecondsSinceEpoch,
    'detail': detail,
    'failureCode': failureCode,
  };
  factory OutboxEntry.fromMap(Map<String, dynamic> m) {
    if (m['schema'] != 1 ||
        m['bundle'] is! Map ||
        m['answers'] is! List ||
        m['localId'] is! String ||
        (m['localId'] as String).isEmpty ||
        m['completedAtMs'] is! int ||
        m['retries'] is! int ||
        (m['retries'] as int) < 0 ||
        !['waiting', 'blocked', 'accepted', 'graded'].contains(m['status']) ||
        m['detail'] is! String) {
      throw const FormatException('Unreadable queued submission.');
    }
    final d = decodeDownload(Map<String, dynamic>.from(m['bundle'] as Map));
    final a = List<int>.from(m['answers'] as List);
    if (a.length != d.task.material.questions.length ||
        a.any((v) => v < 0 || v > 2)) {
      throw const FormatException('Invalid queued answers.');
    }
    DateTime? date(String key) => m[key] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(m[key] as int, isUtc: true);
    final item = OutboxEntry(
      bundle: d,
      answers: List.unmodifiable(a),
      localId: m['localId'] as String,
      completedAt: date('completedAtMs')!,
      status: m['status'] as String,
      retries: m['retries'] as int,
      nextAt: date('nextAtMs'),
      receivedAt: date('receivedAtMs'),
      detail: m['detail'] as String,
      failureCode: m['failureCode'] as String? ?? '',
    );
    if (item.received && item.receivedAt == null) {
      throw const FormatException('Missing receipt time.');
    }
    if (item.status == 'graded' && d.result == null) {
      throw const FormatException('Missing graded result.');
    }
    return item;
  }
  OutboxEntry update({
    String? status,
    int? retries,
    DateTime? nextAt,
    String? detail,
    String? failureCode,
    SendReceipt? receipt,
    DateTime? receivedAt,
  }) => OutboxEntry(
    bundle: receipt == null
        ? bundle
        : OfflineDownload(
            task: ReadingTask(
              bundle.task.id,
              bundle.task.material,
              bundle.task.studentId,
              classId: bundle.task.classId,
              dueAt: bundle.task.dueAt,
              readAloudMode: bundle.task.readAloudMode,
              submitted: true,
            ),
            savedAt: bundle.savedAt,
            result: receipt.result,
          ),
    answers: answers,
    localId: localId,
    completedAt: completedAt,
    status: status ?? this.status,
    retries: retries ?? this.retries,
    nextAt: nextAt,
    detail: detail ?? this.detail,
    failureCode: failureCode ?? this.failureCode,
    receivedAt: receivedAt ?? this.receivedAt,
  );
}

String failureDetail(String code) => switch (code) {
  'conflict' =>
    'Different answers were already submitted from another device. Your local answers were kept.',
  'permission-denied' =>
    'Access was denied. Check your account or ask your teacher, then check again.',
  'unauthenticated' => 'Sign in again to send these answers.',
  'missing' =>
    'This assignment is no longer available. Your answers were kept.',
  'changed' =>
    'This activity no longer matches the saved version. Ask your teacher.',
  'resource-exhausted' => 'Service quota reached. Try Sync now later.',
  'unreadable' =>
    'This saved submission cannot be read. It has been preserved.',
  _ => 'Sending was not confirmed. Your answers are safe on this device.',
};

class SubmissionOutbox extends ChangeNotifier {
  SubmissionOutbox({
    required this.session,
    required this.isActive,
    required this.send,
    DateTime Function()? clock,
    this.onReceipt,
    this.requestTimeout = const Duration(seconds: 20),
  }) : clock = clock ?? DateTime.now;
  final WorkSession session;
  final bool Function() isActive;
  final Future<SendReceipt> Function(OutboxEntry) send;
  final Future<void> Function(OutboxEntry, SendReceipt)? onReceipt;
  final DateTime Function() clock;
  final Duration requestTimeout;
  Timer? _timer;
  bool _disposed = false, _paused = false;
  bool _started = false, _resumeAuthOnStart = false;
  Future<SendReceipt>? _networkPending;
  Future<void>? _drain;
  Future<void> _enqueueTail = Future.value();
  String? sendingId;
  String? storageError;
  bool get active => !_disposed && isActive();
  bool get syncing => _drain != null;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _guard() {
    if (!active) throw StateError('This account session has ended.');
  }

  Future<List<OutboxEntry>> entries() async {
    _guard();
    final rows = await session.list('outbox');
    _guard();
    return rows
        .where((r) => r.value['unreadable'] != true)
        .map((r) => OutboxEntry.fromMap(r.value))
        .toList();
  }

  Future<List<SavedWork>> records() async {
    _guard();
    final r = await session.list('outbox');
    _guard();
    return r;
  }

  Future<OutboxEntry?> read(String id) async {
    _guard();
    final m = await session.read('outbox', id);
    _guard();
    return m == null ? null : OutboxEntry.fromMap(m);
  }

  Future<OutboxEntry> enqueue(ReadingTask task, List<int> answers, String id) {
    final snapshot = OutboxEntry.fromMap(
      OutboxEntry.create(task, answers, id, clock()).toMap(),
    );
    final result = _enqueueTail.then((_) async {
      _guard();
      final old = await read(task.id);
      if (old != null) return old;
      await session.write('outbox', task.id, snapshot.toMap());
      _guard();
      final saved = await read(task.id);
      if (saved == null) throw StateError('Submission not saved.');
      _notify();
      return saved;
    });
    _enqueueTail = result.then<void>(
      (_) {},
      onError: (Object e, StackTrace s) {},
    );
    return result;
  }

  void start() {
    if (!active) return;
    _paused = false;
    if (!_started) {
      _resumeAuthOnStart = true;
      _started = true;
    }
    _timer ??= Timer.periodic(const Duration(seconds: 30), (_) {
      if (active) unawaited(sync());
    });
    unawaited(sync());
  }

  void pause() {
    _paused = true;
    _timer?.cancel();
    _timer = null;
  }

  Future<void> sync({bool manual = false, bool recheck = false}) {
    if (!active || (!manual && _paused) || _networkPending != null) {
      return Future.value();
    }
    if (_drain != null) return _drain!;
    // Install the single-flight guard before the first asynchronous read.
    final completion = Completer<void>();
    _drain = completion.future;
    _notify();
    () async {
      try {
        await _run(manual: manual, recheck: recheck);
      } catch (_) {
        storageError =
            'Could not update the queue. Your saved answers were kept.';
      } finally {
        sendingId = null;
        _drain = null;
        _notify();
        completion.complete();
      }
    }();
    return completion.future;
  }

  Future<void> _run({required bool manual, required bool recheck}) async {
    storageError = null;
    final rows = await records();
    final retryAuth = _resumeAuthOnStart;
    _resumeAuthOnStart = false;
    for (final row in rows) {
      if (!active || (!manual && _paused) || _networkPending != null) return;
      OutboxEntry item;
      try {
        item = OutboxEntry.fromMap(row.value);
      } catch (_) {
        continue;
      }
      if (item.status == 'graded' || (item.status == 'accepted' && !manual)) {
        continue;
      }
      if (item.status == 'blocked' &&
          !recheck &&
          !(manual &&
              [
                'resource-exhausted',
                'unauthenticated',
              ].contains(item.failureCode)) &&
          !(retryAuth && item.failureCode == 'unauthenticated')) {
        continue;
      }
      if (!manual && item.nextAt != null && clock().isBefore(item.nextAt!)) {
        continue;
      }
      sendingId = item.id;
      _notify();
      var serverReturned = false;
      try {
        _guard();
        final request = send(item);
        _networkPending = request;
        unawaited(
          request.then<void>(
            (_) {
              _networkPending = null;
            },
            onError: (Object e, StackTrace s) {
              _networkPending = null;
            },
          ),
        );
        final receipt = await request.timeout(requestTimeout);
        serverReturned = true;
        _guard();
        final received = item.update(
          status: receipt.result == null ? 'accepted' : 'graded',
          receipt: receipt,
          receivedAt: clock(),
          detail: '',
        );
        await session.write('outbox', item.id, received.toMap());
        _guard();
        // Receipt is durable before cleanup. A cleanup failure cannot un-accept it.
        try {
          await onReceipt?.call(received, receipt);
        } catch (_) {
          storageError =
              'Received by the server; a local draft or download could not be updated.';
        }
      } catch (e) {
        if (!active) return;
        if (item.received) {
          try {
            await session.write(
              'outbox',
              item.id,
              item
                  .update(
                    detail:
                        'Could not refresh grading; the previous receipt is kept. Use Sync now when connected.',
                  )
                  .toMap(),
            );
          } catch (_) {
            storageError =
                'Could not refresh grading. The previous receipt is kept.';
          }
          sendingId = null;
          _notify();
          continue;
        }
        final code = e is SendFailure
            ? e.code
            : e is TimeoutException
            ? 'deadline-exceeded'
            : serverReturned
            ? 'local-save'
            : 'invalid';
        final retry = [
          'unavailable',
          'network-request-failed',
          'deadline-exceeded',
          'aborted',
          'local-save',
        ].contains(code);
        final count = item.retries + 1;
        final seconds = (5 * (1 << (count - 1).clamp(0, 6))).clamp(5, 300);
        final next = item.update(
          status: retry ? 'waiting' : 'blocked',
          retries: count,
          nextAt: retry ? clock().add(Duration(seconds: seconds)) : null,
          failureCode: code,
          detail:
              '${failureDetail(code)}${e is SendFailure && e.serverStatus != null ? '\nServer status: ${e.serverStatus}' : ''}',
        );
        try {
          await session.write('outbox', item.id, next.toMap());
        } catch (_) {
          storageError =
              'Could not update send status. Saved answers were kept.';
        }
      }
      sendingId = null;
      _notify();
    }
  }

  @override
  void dispose() {
    pause();
    _disposed = true;
    super.dispose();
  }
}
