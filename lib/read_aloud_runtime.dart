import 'dart:async';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'audio_capture.dart';
import 'audio_playback.dart';
import 'audio_work.dart';
import 'domain.dart';
import 'read_aloud_api.dart';
import 'read_aloud_models.dart';
import 'recording_service.dart';
export 'audio_work.dart' show LocalAudioTake;
export 'read_aloud_models.dart';

class ReadAloudSnapshot {
  const ReadAloudSnapshot({
    required this.assignmentId,
    this.task,
    this.takes = const [],
    this.history,
    this.selectedTakeId,
    this.quizEligible = false,
    this.recording = false,
    this.elapsed = Duration.zero,
    this.errorCode,
    this.busy = false,
  });
  final String assignmentId;
  final ReadingTask? task;
  final List<LocalAudioTake> takes;
  final ReadAloudHistory? history;
  final String? selectedTakeId, errorCode;
  final bool quizEligible, recording, busy;
  final Duration elapsed;
  String? get acceptedPracticeFinalId {
    if (task?.readAloudMode != 'practice') return null;
    final id = history?.currentFinalTakeId;
    return history?.takes.any((t) => t.id == id && t.received) == true
        ? id
        : null;
  }

  bool get practiceConflict =>
      acceptedPracticeFinalId != null &&
      takes.any(
        (t) => t.id != acceptedPracticeFinalId && t.saved && !t.received,
      );

  String? get requiredTakeId {
    if (task?.readAloudMode == 'practice') {
      return acceptedPracticeFinalId ??
          selectedTakeId ??
          history?.currentFinalTakeId;
    }
    final remoteId = history?.requiredTakeId;
    final remote = history?.takes.where((t) => t.id == remoteId).firstOrNull;
    LocalAudioTake? newest;
    for (final t in takes) {
      if (newest == null || t.take.ordinal > newest.take.ordinal) newest = t;
    }
    if (newest != null && newest.take.ordinal >= (remote?.ordinal ?? 0)) {
      return newest.id;
    }
    return remoteId;
  }

  bool get received {
    final id = requiredTakeId;
    if (id == null && history?.legacyReceipt?.acceptedAt != null) return true;
    return id != null &&
        (takes.any((t) => t.id == id && t.received) ||
            (history?.takes.any((t) => t.id == id && t.received) ?? false));
  }

  bool get pending => takes.any((t) => t.submitted && !t.received);
  bool get retakePending =>
      !received &&
      ((history?.takes.any((t) => t.received) ?? false) ||
          history?.legacyReceipt?.acceptedAt != null ||
          takes.any((t) => t.received));
  String get errorMessage => audioFailureMessage(errorCode);
}

String audioFailureMessage(String? code) => switch (code) {
  null => '',
  'microphone-permission' => 'Allow microphone access in Settings to record.',
  'recording-auth-required' || 'unauthorized' =>
    'Recording is unavailable for this account. Ask an administrator to enable it.',
  'demo-unavailable' => 'Real recording is unavailable in the demo.',
  'capture-cancelled' => 'Recording start was cancelled.',
  'take-limit' => 'No takes remain. Ask your teacher if you need another.',
  'local-save' =>
    'Could not save this recording. Your existing audio was kept.',
  'file-too-large' =>
    'The recording is too large to submit. Its history was kept.',
  'practice-final-exists' =>
    'Another practice recording was received. Your local recording was kept.',
  'superseded' => 'This take is no longer authorized. Ask your teacher.',
  'unreadable' => 'Some saved audio cannot be read. It has been preserved.',
  'offline-unavailable' =>
    'Download this passage while signed in before offline practice.',
  'timeout' =>
    'Sending was not confirmed. Your recording was kept. Try Sync now later.',
  'storage-limit' ||
  'egress-limit' => 'Recording service quota reached. Your audio was kept.',
  _ => 'Recording was not confirmed. Your saved audio was kept.',
};

class ReadAloudRuntime extends ChangeNotifier {
  ReadAloudRuntime({
    required this.userId,
    required this.work,
    required ReadAloudApi api,
    required this.capture,
    required this.playback,
    required this.isActive,
    this.offlinePracticeAllowed,
    this.available = true,
    this.requestTimeout = const Duration(seconds: 45),
    DateTime Function()? clock,
  }) : api = api is GatewayReadAloudApi ? api.retainingTransport() : api,
       clock = clock ?? DateTime.now {
    _interruptions = capture.interruptions.listen((_) {
      unawaited(stopCapture());
    });
    _playbackErrors = playback.errors.listen((code) {
      if (active) {
        playbackError = 'Playback is unavailable. Your recording was kept.';
        _notify();
      }
    });
  }
  final String userId;
  final AudioWork work;
  final ReadAloudApi api;
  final AudioCapture capture;
  final AudioPlayback playback;
  final bool Function() isActive;
  final Future<bool> Function(ReadingTask)? offlinePracticeAllowed;
  final bool available;
  final Duration requestTimeout;
  final DateTime Function() clock;
  final _items = <String, AudioAssignment>{}, _errors = <String, String>{};
  final _playbackFiles = <String, String>{};
  Future<void> _tail = Future.value(), _mutationTail = Future.value();
  Future<void>? _sync, _nativeStart, _stopping;
  Future<Object?>? _pending;
  bool _disposed = false, _foreground = true, _deactivated = false;
  String? _recordingAssignment, _recordingTake;
  DateTime? _captureAt;
  Timer? _timer, _syncTimer;
  late final StreamSubscription<void> _interruptions;
  bool get active => !_disposed && !_deactivated && isActive();
  bool get syncing => _sync != null;
  bool get recording => _recordingTake != null;
  String? get recordingAssignmentId => _recordingAssignment;
  int _captureGeneration = 0, _playbackGeneration = 0;
  String? storageError, playbackError;
  late final StreamSubscription<String> _playbackErrors;
  List<ReadAloudSnapshot> get snapshots =>
      _items.keys.map(snapshot).toList(growable: false);
  ReadAloudSnapshot snapshot(String id) {
    final a = _items[id];
    return ReadAloudSnapshot(
      assignmentId: id,
      task: a?.task,
      takes: List.unmodifiable(a?.takes ?? []),
      history: a?.history,
      selectedTakeId: a?.selectedTakeId,
      quizEligible: a?.quizEligible ?? false,
      recording: _recordingAssignment == id,
      elapsed: _recordingAssignment == id && _captureAt != null
          ? clock().difference(_captureAt!)
          : Duration.zero,
      errorCode: _errors[id],
      busy:
          _sync != null ||
          _pending != null ||
          _stopping != null ||
          _nativeStart != null,
    );
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _guard() {
    if (!active) throw const RecordingFailure('account-changed');
  }

  Future<void> _ordered(Future<void> Function() action) {
    final r = _tail.then((_) async {
      if (!active) return;
      await action();
    });
    _tail = r.catchError((Object _) {});
    return r;
  }

  // Metadata commits have their own queue: native Stop never waits for HTTP.
  Future<void> _commit(Future<void> Function() action) {
    final result = _mutationTail.then((_) => action());
    _mutationTail = result.catchError((Object _) {});
    return result;
  }

  Future<void> _persist(AudioAssignment a) async {
    _guard();
    await work.save(a);
    _guard();
    _items[a.task.id] = a;
    _notify();
  }

  Future<void> _save(AudioAssignment a) => _commit(() => _persist(a));
  Future<void> _mutate(
    String id,
    AudioAssignment Function(AudioAssignment) change,
  ) => _commit(() => _persist(change(_items[id]!)));

  String _code(Object e) => e is RecordingFailure
      ? e.code
      : e is TimeoutException
      ? 'timeout'
      : 'local-save';
  Future<T> _request<T>(Future<T> Function() send) async {
    _guard();
    if (_pending != null) throw const RecordingFailure('recording-busy');
    final request = send();
    _pending = request;
    unawaited(
      request.then<void>(
        (_) {
          if (identical(_pending, request)) _pending = null;
          _notify();
        },
        onError: (Object e, StackTrace s) {
          if (identical(_pending, request)) _pending = null;
          _notify();
        },
      ),
    );
    final result = await request.timeout(requestTimeout);
    _guard();
    return result;
  }

  AudioAssignment _replace(AudioAssignment a, LocalAudioTake t) => a.copyWith(
    takes: [
      for (final old in a.takes)
        if (old.id == t.id) t else old,
    ],
  );
  Future<void> restore() => _ordered(() async {
    try {
      await work.clearTemporaryPlayback();
      final assignments = await work.list();
      if (work.unreadableEntries.isNotEmpty) {
        storageError = audioFailureMessage('unreadable');
        _notify();
      }
      for (final a in assignments) {
        _guard();
        try {
          await _loadLocal(a.task);
        } catch (_) {
          storageError = audioFailureMessage('unreadable');
          _notify();
        }
      }
    } catch (_) {
      storageError = audioFailureMessage('unreadable');
      _notify();
    }
  });
  Future<void> _loadLocal(ReadingTask task) async {
    if (_items.containsKey(task.id)) return;
    var a = await work.read(task.id) ?? AudioAssignment(task: task);
    _guard();
    _items[task.id] = a;
    for (final t
        in a.takes
            .where(
              (t) =>
                  t.captureBegan &&
                  !t.saved &&
                  ['authorized', 'started', 'failed'].contains(t.state),
            )
            .toList()) {
      try {
        final info = await work.finalize(task.id, t.id);
        final recovered = _event(
          t,
          'interrupted',
        ).copyWith(saved: true, hash: info.hash, bytes: info.bytes);
        a = _replace(a, recovered).copyWith(quizEligible: true);
        await _save(a);
      } catch (_) {
        a = _replace(a, _event(t, 'failed'));
        await _save(a);
      }
    }
  }

  Future<void> load(ReadingTask task) => _ordered(() async {
    try {
      await _loadLocal(task);
      if (available && !recording && _stopping == null) {
        final source = api;
        if (task.readAloudMode == null) {
          if (source is LegacyReadAloudApi) {
            final receipt = await _request(
              () => (source as LegacyReadAloudApi).statusLegacy(
                userId: userId,
                assignmentId: task.id,
              ),
            );
            await _mergeHistory(
              task.id,
              ReadAloudHistory(
                assignmentId: task.id,
                mode: 'legacy',
                takes: const [],
                remainingStarts: 0,
                legacyReceipt: receipt,
              ),
            );
          }
        } else {
          final h = await _request(
            () => api.history(userId: userId, assignmentId: task.id),
          );
          await _mergeHistory(task.id, h);
        }
      }
      _errors.remove(task.id);
    } catch (e) {
      if (active) _errors[task.id] = _code(e);
    }
    _notify();
  });
  Future<void> _mergeHistory(String id, ReadAloudHistory h) async {
    if (h.assignmentId != id) throw const RecordingFailure('invalid-response');
    await _mutate(id, (a) {
      var eligible =
          a.quizEligible ||
          h.takes.any((t) => t.received) ||
          h.legacyReceipt?.acceptedAt != null;
      final ts = [
        for (final t in a.takes)
          (() {
            final matches = h.takes.where((x) => x.id == t.id);
            if (matches.isEmpty) return t;
            final remote = matches.first;
            if (remote.received) eligible = true;
            return t.copyWith(
              clearRetry: remote.received,
              take: ReadAloudTake(
                id: t.id,
                ordinal: remote.ordinal,
                origin: remote.origin,
                state: remote.received ? 'received' : t.state,
                superseded: remote.superseded,
                sequence: t.take.sequence,
                startedAt: remote.startedAt,
                deviceStartedAt: t.take.deviceStartedAt,
                feedback: remote.feedback,
                reviewedAt: remote.reviewedAt,
                receipt: remote.received ? remote.receipt : t.receipt,
                events: t.take.events,
              ),
            );
          })(),
      ];
      return a.copyWith(takes: ts, history: h, quizEligible: eligible);
    });
  }

  LocalAudioTake _event(LocalAudioTake t, String state) {
    if (t.take.events.length >= 64) {
      throw const RecordingFailure('history-limit');
    }
    final events = [
      ...t.take.events,
      ReadAloudEvent(
        sequence: t.take.events.length + 1,
        state: state,
        deviceAt: clock().toUtc(),
      ),
    ];
    return t.copyWith(
      take: t.take.copyWith(state: state, events: events),
    );
  }

  void _validateStart(int generation) {
    _guard();
    if (!_foreground || generation != _captureGeneration) {
      throw const RecordingFailure('capture-cancelled');
    }
  }

  Future<void> start(ReadingTask task) {
    final generation = _captureGeneration;
    return _ordered(() async {
      try {
        _validateStart(generation);
        _errors.remove(task.id);
        if (!available) throw const RecordingFailure('demo-unavailable');
        if (!_foreground ||
            recording ||
            _pending != null ||
            _stopping != null ||
            _nativeStart != null) {
          throw const RecordingFailure('recording-busy');
        }
        if (task.studentId != userId ||
            !['practice', 'assessed'].contains(task.readAloudMode)) {
          throw const RecordingFailure('forbidden');
        }
        await _loadLocal(task);
        _validateStart(generation);
        if (!await capture.hasPermission()) {
          throw const RecordingFailure('microphone-permission');
        }
        _validateStart(generation);
        var a = _items[task.id]!;
        if (task.readAloudMode == 'practice' &&
            (a.takes.length >= 3 ||
                a.history?.currentFinalTakeId != null ||
                a.takes.any((t) => t.submitted || t.received))) {
          throw const RecordingFailure('take-limit');
        }
        if (a.requestId == null) {
          a = a.copyWith(requestId: audioUuid(), requestAt: clock().toUtc());
          await _save(a);
        }
        _validateStart(generation);
        ReadAloudTake authorized;
        try {
          authorized = await _request(
            () => api.start(
              userId: userId,
              assignmentId: task.id,
              requestId: a.requestId!,
              deviceStartedAt: a.requestAt,
            ),
          );
        } catch (e) {
          if (task.readAloudMode != 'practice' ||
              ![
                'recording-service-unavailable',
                'timeout',
              ].contains(_code(e)) ||
              _pending != null) {
            rethrow;
          }
          if (!(await offlinePracticeAllowed?.call(task) ?? false)) {
            throw const RecordingFailure('offline-unavailable');
          }
          _validateStart(generation);
          authorized = ReadAloudTake(
            id: a.requestId!,
            ordinal: a.takes.length + 1,
            origin: 'offline',
            state: 'authorized',
            deviceStartedAt: a.requestAt,
          );
        }
        _validateStart(generation);
        if (!_foreground) throw const RecordingFailure('recording-busy');
        if (authorized.superseded ||
            authorized.state != 'authorized' ||
            authorized.received) {
          throw const RecordingFailure('superseded');
        }
        if (a.takes.any((t) => t.id == authorized.id && t.captureBegan)) {
          await _save(a.copyWith(clearRequest: true));
          throw const RecordingFailure('take-limit');
        }
        var t = LocalAudioTake(take: authorized, captureBegan: true);
        t = _event(t, 'started');
        a = a.copyWith(
          takes: [...a.takes.where((t) => t.id != authorized.id), t],
          clearRequest: true,
        );
        await _save(a);
        final path = await work.capturePath(task.id, t.id);
        _validateStart(generation);
        if (!_foreground) throw const RecordingFailure('recording-busy');
        _recordingAssignment = task.id;
        _recordingTake = t.id;
        _captureAt = clock();
        try {
          await playback.stop();
          _validateStart(generation);
          final nativeStart = capture.start(path);
          _nativeStart = nativeStart;
          try {
            await nativeStart;
          } finally {
            _nativeStart = null;
          }
          if (!active || !_foreground || generation != _captureGeneration) {
            await _endCapture(interrupted: true);
            return;
          }
        } catch (e) {
          await capture.stop();
          _recordingAssignment = null;
          _recordingTake = null;
          await _mutate(
            task.id,
            (current) => _replace(
              current,
              _event(current.takes.firstWhere((x) => x.id == t.id), 'failed'),
            ),
          );
          rethrow;
        }
        _timer?.cancel();
        _timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
          if (!active ||
              !_foreground ||
              clock().difference(_captureAt!).inMilliseconds >= 179000) {
            unawaited(stopCapture());
            return;
          }
          final id = _recordingTake;
          if (id != null) {
            unawaited(
              work.captureBytes(task.id, id).then((n) {
                if (n >= 1990000) unawaited(stopCapture());
              }),
            );
          }
          _notify();
        });
      } catch (e) {
        if (active) _errors[task.id] = _code(e);
      }
      _notify();
    });
  }

  /// Cancels pending starts synchronously. Pending HTTP responses never delay Stop.
  Future<void> stop(ReadingTask task, {bool interrupted = false}) async {
    _captureGeneration++;
    _playbackGeneration++;
    final stopping = _recordingAssignment == task.id && _nativeStart == null
        ? _endCapture(interrupted: interrupted)
        : Future<void>.value();
    await playback.stop();
    await stopping;
  }

  Future<void> stopCapture() async {
    _captureGeneration++;
    _playbackGeneration++;
    try {
      if (_nativeStart == null) await _endCapture(interrupted: true);
      await playback.stop();
    } catch (e) {
      if (active) {
        storageError = audioFailureMessage(_code(e));
        _notify();
      }
    }
  }

  Future<void> _endCapture({required bool interrupted}) {
    if (_stopping != null) return _stopping!;
    if (_recordingTake == null) return Future.value();
    final c = Completer<void>();
    _stopping = c.future;
    _stopInternal(interrupted: interrupted).then(
      (_) {
        _stopping = null;
        c.complete();
      },
      onError: (Object e, StackTrace stack) {
        _stopping = null;
        c.completeError(e, stack);
      },
    );
    return c.future;
  }

  Future<void> _stopInternal({required bool interrupted}) async {
    final assignment = _recordingAssignment, id = _recordingTake;
    if (assignment == null || id == null) return;
    _timer?.cancel();
    _timer = null;
    final duration = clock()
        .difference(_captureAt!)
        .inMilliseconds
        .clamp(0, 179000);
    _recordingAssignment = null;
    _recordingTake = null;
    _captureAt = null;
    try {
      await capture.stop();
      final info = await work.finalize(assignment, id);
      await _mutate(assignment, (a) {
        final t = a.takes.firstWhere((t) => t.id == id);
        final stopped = _event(t, interrupted ? 'interrupted' : 'stopped')
            .copyWith(
              saved: true,
              bytes: info.bytes,
              hash: info.hash,
              durationMs: duration,
            );
        return _replace(
          a,
          stopped,
        ).copyWith(quizEligible: true, selectedTakeId: id);
      });
      _errors.remove(assignment);
    } catch (e) {
      if (active) {
        _errors[assignment] = _code(e);
        try {
          await _mutate(
            assignment,
            (current) => _replace(
              current,
              _event(current.takes.firstWhere((t) => t.id == id), 'failed'),
            ),
          );
        } catch (_) {
          storageError = audioFailureMessage('local-save');
        }
      }
    }
    _notify();
  }

  Future<void> select(ReadingTask task, String takeId) => _ordered(() async {
    try {
      var a = _items[task.id]!;
      final t = a.takes.firstWhere((t) => t.id == takeId);
      if (!t.saved ||
          t.state == 'discarded' ||
          t.submitted ||
          a.takes.any((t) => t.submitted)) {
        throw const RecordingFailure('recording-conflict');
      }
      if (a.selectedTakeId == takeId) return;
      // Keep one event available for the final submission selection.
      if (t.take.events.length >= 63) {
        throw const RecordingFailure('history-limit');
      }
      await _mutate(
        task.id,
        (current) => _replace(
          current,
          _event(current.takes.firstWhere((t) => t.id == takeId), 'selected'),
        ).copyWith(selectedTakeId: takeId),
      );
      _errors.remove(task.id);
    } catch (e) {
      _errors[task.id] = _code(e);
      _notify();
    }
  });
  Future<void> submit(ReadingTask task, String takeId) => _ordered(() async {
    try {
      if (recording || _stopping != null) {
        throw const RecordingFailure('recording-busy');
      }
      final a = _items[task.id]!;
      final t = a.takes.firstWhere((t) => t.id == takeId);
      if (!t.saved ||
          t.state == 'discarded' ||
          (task.readAloudMode == 'practice' &&
              (snapshot(task.id).acceptedPracticeFinalId != null ||
                  a.takes.any((x) => x.submitted && x.id != takeId)))) {
        throw const RecordingFailure('recording-conflict');
      }
      final bytes = await work.readBytes(task.id, takeId);
      if (sha256.convert(bytes).toString() != t.hash) {
        throw const RecordingFailure('recording-conflict');
      }
      await _save(
        _replace(
          a,
          t.submitted
              ? t
              : (t.take.events.lastOrNull?.state == 'selected'
                        ? t
                        : _event(t, 'selected'))
                    .copyWith(submitted: true),
        ).copyWith(selectedTakeId: takeId),
      );
      _errors.remove(task.id);
      unawaited(_syncQueue(manual: false));
    } catch (e) {
      if (active) _errors[task.id] = _code(e);
      _notify();
    }
  });
  Future<void> discard(ReadingTask task, String takeId) => _ordered(() async {
    try {
      final a = _items[task.id]!;
      final t = a.takes.firstWhere((t) => t.id == takeId);
      if (t.submitted || task.readAloudMode != 'practice') {
        throw const RecordingFailure('recording-conflict');
      }
      await _mutate(
        task.id,
        (current) => _replace(
          current,
          _event(current.takes.firstWhere((t) => t.id == takeId), 'discarded'),
        ).copyWith(clearSelected: current.selectedTakeId == takeId),
      );
    } catch (e) {
      _errors[task.id] = _code(e);
      _notify();
    }
  });
  bool get _canSync =>
      active &&
      _foreground &&
      available &&
      !recording &&
      _stopping == null &&
      _nativeStart == null &&
      _pending == null;
  Future<void> syncNow() => _syncQueue(manual: true);
  Future<void> _syncQueue({required bool manual}) {
    if (_sync != null) return _sync!;
    if (!_canSync) return Future.value();
    final c = Completer<void>();
    _sync = c.future;
    _ordered(() async {
      try {
        if (!_canSync) return;
        await _syncAll(manual: manual);
      } catch (e) {
        if (active) storageError = audioFailureMessage(_code(e));
      }
    }).whenComplete(() {
      _sync = null;
      _notify();
      c.complete();
    });
    return c.future;
  }

  Future<void> _syncAll({required bool manual}) async {
    for (final assignment in _items.keys.toList()) {
      if (!_canSync) return;
      var a = _items[assignment]!;
      // Legacy status-only records have no take ledger to synchronize.
      if (a.task.readAloudMode == null && a.takes.isEmpty) continue;
      bool due(LocalAudioTake t) =>
          manual || t.nextAt == null || !clock().isBefore(t.nextAt!);
      bool conflicting(LocalAudioTake t) {
        final finalId = snapshot(assignment).acceptedPracticeFinalId;
        return finalId != null && t.id != finalId;
      }

      bool pending(LocalAudioTake t) =>
          (t.submitted && !t.received && !conflicting(t)) ||
          t.take.events.length > t.sentSequence;
      try {
        if (manual || a.takes.any((t) => due(t) && pending(t))) {
          final history = await _request(
            () => api.history(userId: userId, assignmentId: assignment),
          );
          await _mergeHistory(assignment, history);
          a = _items[assignment]!;
        }
        final offline = a.takes
            .where(
              (t) =>
                  t.origin == 'offline' &&
                  due(t) &&
                  t.take.events.length > t.sentSequence,
            )
            .toList();
        for (var i = 0; i < offline.length; i += 20) {
          if (!_canSync) return;
          final batch = offline.skip(i).take(20).map((t) => t.take).toList();
          final h = await _request(
            () => api.syncOffline(
              userId: userId,
              assignmentId: assignment,
              takes: batch,
            ),
          );
          await _mergeHistory(assignment, h);
          for (final imported in batch) {
            final current = _items[assignment]!.takes.firstWhere(
              (t) => t.id == imported.id,
            );
            await _save(
              _replace(
                _items[assignment]!,
                current.copyWith(
                  sentSequence: imported.events.length,
                  clearRetry: true,
                ),
              ),
            );
          }
        }
        a = _items[assignment]!;
        for (final initial in a.takes.toList()) {
          if (!_canSync) return;
          var t = _items[assignment]!.takes.firstWhere(
            (t) => t.id == initial.id,
          );
          if (!manual && t.nextAt != null && clock().isBefore(t.nextAt!)) {
            continue;
          }
          if (t.origin == 'online') {
            for (final e
                in t.take.events
                    .where((e) => e.sequence > t.sentSequence)
                    .toList()) {
              if (!_canSync) return;
              final history = await _request(
                () => api.transition(
                  userId: userId,
                  assignmentId: assignment,
                  takeId: t.id,
                  event: e,
                ),
              );
              await _mergeHistory(assignment, history);
              t = _items[assignment]!.takes
                  .firstWhere((value) => value.id == t.id)
                  .copyWith(sentSequence: e.sequence);
              await _save(_replace(_items[assignment]!, t));
            }
          }
          if (!t.submitted || t.received || conflicting(t)) continue;
          final bytes = await work.readBytes(assignment, t.id);
          if (sha256.convert(bytes).toString() != t.hash ||
              bytes.length != t.bytes) {
            throw const RecordingFailure('recording-conflict');
          }
          if (!_canSync) return;
          final receipt = await _request(
            () => api.upload(
              userId: userId,
              assignmentId: assignment,
              takeId: t.id,
              bytes: bytes,
            ),
          );
          if (receipt.assignmentId != assignment ||
              receipt.takeId != t.id ||
              receipt.acceptedAt == null) {
            throw const RecordingFailure('receipt-pending');
          }
          await _save(
            _replace(
              _items[assignment]!,
              t.copyWith(
                clearRetry: true,
                take: t.take.copyWith(state: 'received', receipt: receipt),
              ),
            ),
          );
        }
        _errors.remove(assignment);
      } catch (e) {
        if (!active) return;
        _errors[assignment] = _code(e);
        for (final t
            in _items[assignment]!.takes
                .where((t) => due(t) && pending(t))
                .toList()) {
          final attempts = t.retries + 1;
          final seconds = (5 * (1 << ((attempts - 1).clamp(0, 6)))).clamp(
            5,
            300,
          );
          try {
            await _save(
              _replace(
                _items[assignment]!,
                t.copyWith(
                  retries: attempts,
                  nextAt: clock().add(Duration(seconds: seconds)),
                  errorCode: _code(e),
                ),
              ),
            );
          } catch (_) {
            storageError = audioFailureMessage('local-save');
          }
        }
        _notify();
      }
    }
  }

  Future<void> removeReceivedCopy(String assignment, String id) =>
      _ordered(() async {
        final a = await work.read(assignment);
        _guard();
        final t = a!.takes.firstWhere((t) => t.id == id);
        if (!t.received) throw StateError('Receipt required before cleanup');
        await _mutate(
          assignment,
          (current) => _replace(
            current,
            current.takes.firstWhere((t) => t.id == id).copyWith(saved: false),
          ),
        );
        await work.removeReceivedCopy(assignment, t);
        _notify();
      });
  Future<void> playLocal(String assignment, String id) async {
    _guard();
    if (recording || !_foreground) {
      throw const RecordingFailure('recording-busy');
    }
    final generation = _playbackGeneration;
    final t = _items[assignment]!.takes.firstWhere((t) => t.id == id);
    if (!t.saved) throw const RecordingFailure('recording-unavailable');
    final path = await work.audioPath(assignment, id);
    _guard();
    if (!_foreground || generation != _playbackGeneration) {
      throw const RecordingFailure('playback-cancelled');
    }
    await playback.play(path);
    if (!active || generation != _playbackGeneration) await playback.stop();
  }

  Future<String> downloadForPlayback(String assignment, String id) async {
    if (recording || !_foreground) {
      throw const RecordingFailure('recording-busy');
    }
    _guard();
    final generation = _playbackGeneration;
    final key = '$assignment/$id';
    if (_playbackFiles.containsKey(key)) return _playbackFiles[key]!;
    final bytes = await _request(
      () => api.download(userId: userId, assignmentId: assignment, takeId: id),
    );
    if (generation != _playbackGeneration) {
      throw const RecordingFailure('playback-cancelled');
    }
    final path = await work.temporaryPlayback(bytes);
    if (!active || generation != _playbackGeneration) {
      await work.removeTemporaryPlayback(path);
      throw const RecordingFailure('playback-cancelled');
    }
    _playbackFiles[key] = path;
    return path;
  }

  Future<void> playReceived(String assignment, String id) async {
    final generation = _playbackGeneration;
    final path = await downloadForPlayback(assignment, id);
    _guard();
    if (generation != _playbackGeneration) {
      throw const RecordingFailure('playback-cancelled');
    }
    await playback.play(path);
    if (!active || generation != _playbackGeneration) await playback.stop();
  }

  Future<void> playLegacyReceived(String assignment) async {
    _guard();
    if (recording || !_foreground) {
      throw const RecordingFailure('recording-busy');
    }
    final source = api;
    if (source is! LegacyReadAloudApi) {
      throw const RecordingFailure('recording-unavailable');
    }
    final generation = _playbackGeneration;
    final key = '$assignment/legacy';
    var path = _playbackFiles[key];
    if (path == null) {
      final bytes = await _request(
        () => (source as LegacyReadAloudApi).downloadLegacy(
          userId: userId,
          assignmentId: assignment,
        ),
      );
      if (generation != _playbackGeneration) {
        throw const RecordingFailure('playback-cancelled');
      }
      path = await work.temporaryPlayback(bytes);
      if (!active || generation != _playbackGeneration) {
        await work.removeTemporaryPlayback(path);
        throw const RecordingFailure('playback-cancelled');
      }
      _playbackFiles[key] = path;
    }
    _guard();
    if (generation != _playbackGeneration) {
      throw const RecordingFailure('playback-cancelled');
    }
    await playback.play(path);
    if (!active || generation != _playbackGeneration) await playback.stop();
  }

  Future<void> clearPlayback() async {
    _playbackGeneration++;
    try {
      await playback.stop();
    } finally {
      _playbackFiles.clear();
      await work.clearTemporaryPlayback();
    }
  }

  void setForeground(bool value) {
    _foreground = value;
    if (!value) {
      unawaited(clearPlayback());
      _syncTimer?.cancel();
      _syncTimer = null;
      unawaited(stopCapture());
    } else if (active) {
      _syncTimer ??= Timer.periodic(const Duration(seconds: 30), (_) {
        unawaited(_syncQueue(manual: false));
      });
      unawaited(_syncQueue(manual: false));
    }
  }

  Future<void> deactivate() async {
    _captureGeneration++;
    if (_deactivated) return;
    _foreground = false;
    _playbackGeneration++;
    _timer?.cancel();
    try {
      final stopping = _nativeStart == null
          ? _endCapture(interrupted: true)
          : Future<void>.value();
      await clearPlayback();
      await stopping;
    } finally {
      _deactivated = true;
      _syncTimer?.cancel();
    }
  }

  @override
  void dispose() {
    _captureGeneration++;
    _playbackGeneration++;
    if (_disposed) return;
    _timer?.cancel();
    _syncTimer?.cancel();
    _disposed = true;
    unawaited(_interruptions.cancel());
    unawaited(_playbackErrors.cancel());
    unawaited(() async {
      try {
        await _nativeStart;
      } catch (_) {}
      try {
        await _stopping;
      } catch (_) {}
      try {
        await capture.stop();
      } catch (_) {}
      try {
        await capture.dispose();
      } catch (_) {}
    }());
    unawaited(
      playback
          .stop()
          .catchError((Object _) {})
          .then((_) => playback.dispose())
          .catchError((Object _) {}),
    );
    unawaited(work.clearTemporaryPlayback().catchError((Object _) {}));
    super.dispose();
  }
}
