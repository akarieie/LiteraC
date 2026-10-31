import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/audio_capture.dart';
import 'package:reading_practice/audio_playback.dart';
import 'package:reading_practice/audio_work.dart';
import 'package:reading_practice/read_aloud_api.dart';
import 'package:reading_practice/read_aloud_runtime.dart';
import 'package:reading_practice/recording_service.dart';
import 'package:reading_practice/domain.dart';
import 'package:reading_practice/local_work.dart';

ReadingTask taskWithMode(String mode) => ReadingTask(
  'activity',
  const ReadingMaterial(
    id: 'm',
    title: 'Read',
    passage: 'Text',
    grade: 7,
    difficulty: 'Introductory',
    questions: [
      ReadingQuestion('Q?', ['a', 'b', 'c'], 'Main idea'),
    ],
  ),
  'student',
  readAloudMode: mode,
);

class Capture implements AudioCapture {
  bool permission = true;
  Completer<bool>? pendingPermission;
  int starts = 0, stops = 0;
  String? path;
  List<int> payload = [1, 2, 3];
  final interrupts = StreamController<void>.broadcast();
  @override
  Stream<void> get interruptions => interrupts.stream;
  @override
  Future<bool> hasPermission() async => pendingPermission?.future ?? permission;
  @override
  Future<void> start(String path) async {
    starts++;
    this.path = path;
  }

  @override
  Future<String?> stop() async {
    stops++;
    if (path != null) await File(path!).writeAsBytes(payload, flush: true);
    return path;
  }

  @override
  Future<void> dispose() async {
    await interrupts.close();
  }
}

class Player implements AudioPlayback {
  @override
  Stream<String> get errors => const Stream.empty();
  @override
  Stream<bool> get playing => const Stream.empty();
  @override
  Future<void> play(String path) async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {}
}

class Api implements ReadAloudApi {
  int starts = 0, uploads = 0, histories = 0;
  final eventCounts = <int>[];
  bool offline = false, failImport = false;
  bool loseStart = false;
  String? startFailure;
  final ids = <String>[];
  Completer<RecordingReceipt>? pending;
  Completer<ReadAloudTake>? pendingStart;
  Completer<Uint8List>? pendingDownload;
  ReadAloudTake take = ReadAloudTake(
    id: '00000000-0000-4000-8000-000000000001',
    ordinal: 1,
    origin: 'online',
    state: 'authorized',
  );
  @override
  Future<ReadAloudTake> start({
    required String userId,
    required String assignmentId,
    required String requestId,
    DateTime? deviceStartedAt,
  }) async {
    starts++;
    ids.add(requestId);
    if (startFailure != null) throw RecordingFailure(startFailure!);
    if (offline || (loseStart && starts == 1)) {
      throw const RecordingFailure('recording-service-unavailable');
    }
    return pendingStart?.future ?? take;
  }

  @override
  Future<ReadAloudHistory> history({
    required String userId,
    required String assignmentId,
  }) async {
    histories++;
    if (offline) throw const RecordingFailure('recording-service-unavailable');
    return ReadAloudHistory(
      assignmentId: assignmentId,
      mode: 'assessed',
      takes: [take],
      remainingStarts: 1,
      requiredTakeId: take.id,
      currentFinalTakeId: take.received ? take.id : null,
    );
  }

  @override
  Future<RecordingReceipt> upload({
    required String userId,
    required String assignmentId,
    required String takeId,
    required Uint8List bytes,
  }) async {
    uploads++;
    return pending?.future ??
        RecordingReceipt(
          id: 'r',
          assignmentId: assignmentId,
          takeId: takeId,
          state: 'accepted',
          bytes: bytes.length,
          durationMs: 1000,
          acceptedAt: DateTime.utc(2026),
        );
  }

  @override
  Future<ReadAloudHistory> transition({
    required String userId,
    required String assignmentId,
    required String takeId,
    required ReadAloudEvent event,
  }) {
    eventCounts.add(event.sequence);
    if (event.sequence > 64) throw const RecordingFailure('history-limit');
    return history(userId: userId, assignmentId: assignmentId);
  }

  @override
  Future<ReadAloudHistory> syncOffline({
    required String userId,
    required String assignmentId,
    required List<ReadAloudTake> takes,
  }) {
    eventCounts.addAll(takes.map((t) => t.events.length));
    if (failImport) throw const RecordingFailure('timeout');
    if (takes.any((t) => t.events.length > 64)) {
      throw const RecordingFailure('history-limit');
    }
    return history(userId: userId, assignmentId: assignmentId);
  }

  @override
  Future<ReadAloudHistory> grantRetry({
    required String userId,
    required String assignmentId,
    required String requestId,
  }) => history(userId: userId, assignmentId: assignmentId);
  @override
  Future<ReadAloudHistory> review({
    required String userId,
    required String assignmentId,
    required String takeId,
    required String feedback,
  }) => history(userId: userId, assignmentId: assignmentId);
  @override
  Future<Uint8List> download({
    required String userId,
    required String assignmentId,
    required String takeId,
  }) async => pendingDownload?.future ?? Uint8List.fromList([1, 2, 3]);
}

class FailingWork extends AudioWork {
  FailingWork({required super.scope, required super.directory});
  bool failStarted = false, failReceipt = false, failSaved = false;
  Completer<void>? holdSaved;
  final saveEntered = Completer<void>();
  @override
  Future<void> save(AudioAssignment a) async {
    if ((failStarted && a.takes.any((t) => t.captureBegan)) ||
        (failReceipt && a.takes.any((t) => t.received)) ||
        (failSaved && a.takes.any((t) => t.saved))) {
      throw const FileSystemException('Disk full');
    }
    if (holdSaved != null && a.takes.any((t) => t.saved)) {
      if (!saveEntered.isCompleted) saveEntered.complete();
      await holdSaved!.future;
    }
    await super.save(a);
  }
}

void main() {
  late Directory dir;
  late Capture capture;
  late Api api;
  late AudioWork work;
  late ReadAloudRuntime runtime;
  final task = taskWithMode('assessed');
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('audio_test');
    capture = Capture();
    api = Api();
    work = AudioWork(scope: 'project/student', directory: () async => dir);
    runtime = ReadAloudRuntime(
      userId: 'student',
      work: work,
      api: api,
      capture: capture,
      playback: Player(),
      isActive: () => true,
      offlinePracticeAllowed: (_) async => true,
      requestTimeout: const Duration(milliseconds: 20),
    );
  });
  tearDown(() async {
    runtime.dispose();
    await Future<void>.delayed(Duration.zero);
    await dir.delete(recursive: true);
  });
  test(
    'sync queued during permission cannot drain during capture or stop persistence',
    () async {
      runtime.dispose();
      final held = FailingWork(
        scope: 'project/student',
        directory: () async => dir,
      );
      capture = Capture()..pendingPermission = Completer();
      runtime = ReadAloudRuntime(
        userId: 'student',
        work: held,
        api: api,
        capture: capture,
        playback: Player(),
        isActive: () => true,
      );
      final starting = runtime.start(task);
      final syncing = runtime.syncNow();
      capture.pendingPermission!.complete(true);
      await starting;
      await syncing;
      expect(runtime.recording, true);
      expect(api.histories, 0);
      held.holdSaved = Completer();
      final stopping = runtime.stop(task);
      await held.saveEntered.future;
      expect(capture.stops, greaterThan(0));
      await runtime.syncNow();
      expect(api.histories, 0);
      api.take = const ReadAloudTake(
        id: '00000000-0000-4000-8000-000000000002',
        ordinal: 2,
        origin: 'online',
        state: 'authorized',
      );
      held.holdSaved!.complete();
      await stopping;
      await runtime.syncNow();
      final snapshot = runtime.snapshot(task.id);
      expect(snapshot.takes.single.saved, true);
      expect(snapshot.quizEligible, true);
      expect(snapshot.requiredTakeId, api.take.id);
      expect((await held.read(task.id))!.history!.requiredTakeId, api.take.id);
    },
  );

  test(
    'restart isolates corrupt metadata and still sends healthy immutable audio',
    () async {
      await runtime.start(task);
      await runtime.stop(task);
      final id = runtime.snapshot(task.id).takes.single.id;
      api.offline = true;
      await runtime.submit(task, id);
      await runtime.syncNow();
      runtime.dispose();
      final metadata = FileWorkStore(
        directory: () async => dir,
      ).forAccount('project/student');
      await metadata.write('audio', 'broken-schema', {'schema': 999});
      final files = await dir
          .list(recursive: true)
          .where((e) => e is File && e.path.endsWith('.json'))
          .cast<File>()
          .toList();
      final corrupt = File('${files.first.parent.path}/corrupt.json');
      await corrupt.writeAsString('{unfinished');
      final before = await corrupt.readAsBytes();
      api.offline = false;
      runtime = ReadAloudRuntime(
        userId: 'student',
        work: work,
        api: api,
        capture: Capture(),
        playback: Player(),
        isActive: () => true,
      );
      await runtime.restore();
      expect(runtime.snapshots.length, 1);
      expect(runtime.storageError, contains('preserved'));
      await runtime.syncNow();
      expect(runtime.snapshot(task.id).received, true);
      expect(await corrupt.readAsBytes(), before);
      expect(await metadata.read('audio', 'broken-schema'), {'schema': 999});
    },
  );

  for (final origin in ['online', 'offline']) {
    test(
      '$origin selection is idempotent and reserves submission event budget',
      () async {
        final p = taskWithMode('practice');
        api.offline = origin == 'offline';
        await runtime.start(p);
        await runtime.stop(p);
        final id = runtime.snapshot(p.id).takes.single.id;
        for (var i = 0; i < 65; i++) {
          await runtime.select(p, id);
        }
        expect(runtime.snapshot(p.id).takes.single.take.events.length, 2);
        var a = (await work.read(p.id))!;
        final t = a.takes.single;
        a = a.copyWith(
          takes: [
            t.copyWith(
              take: t.take.copyWith(
                events: [
                  for (var i = 1; i <= 63; i++)
                    ReadAloudEvent(
                      sequence: i,
                      state: i == 1 ? 'started' : 'stopped',
                    ),
                ],
              ),
            ),
          ],
          clearSelected: true,
        );
        await work.save(a);
        runtime.dispose();
        runtime = ReadAloudRuntime(
          userId: 'student',
          work: work,
          api: api,
          capture: Capture(),
          playback: Player(),
          isActive: () => true,
        );
        await runtime.restore();
        await runtime.select(p, id);
        expect(runtime.snapshot(p.id).takes.single.take.events.length, 63);
        expect(runtime.snapshot(p.id).errorCode, 'history-limit');
        api.offline = false;
        await runtime.submit(p, id);
        await runtime.syncNow();
        expect(runtime.snapshot(p.id).received, true);
        expect(runtime.snapshot(p.id).takes.single.take.events.length, 64);
        expect(api.eventCounts.every((n) => n <= 64), true);
        // Existing exhausted histories remain recoverable, never silently
        // trimmed or changed to a submitted state the server cannot accept.
        await work.save(
          a.copyWith(
            takes: [
              t.copyWith(
                take: t.take.copyWith(
                  state: 'stopped',
                  events: [
                    for (var i = 1; i <= 64; i++)
                      ReadAloudEvent(
                        sequence: i,
                        state: i == 1 ? 'started' : 'stopped',
                      ),
                  ],
                ),
              ),
            ],
            clearSelected: true,
          ),
        );
        runtime.dispose();
        runtime = ReadAloudRuntime(
          userId: 'student',
          work: work,
          api: api,
          capture: Capture(),
          playback: Player(),
          isActive: () => true,
        );
        await runtime.restore();
        await runtime.submit(p, id);
        expect(runtime.snapshot(p.id).errorCode, 'history-limit');
        expect(runtime.snapshot(p.id).takes.single.submitted, false);
        expect(runtime.snapshot(p.id).takes.single.take.events.length, 64);
        expect(await work.readBytes(p.id, id), [1, 2, 3]);
      },
    );
  }

  test('urgent stop merges with an earlier held metadata mutation', () async {
    final task = taskWithMode('practice');
    runtime.dispose();
    final held = FailingWork(
      scope: 'project/student',
      directory: () async => dir,
    );
    capture = Capture();
    runtime = ReadAloudRuntime(
      userId: 'student',
      work: held,
      api: api,
      capture: capture,
      playback: Player(),
      isActive: () => true,
    );
    await runtime.start(task);
    await runtime.stop(task);
    final first = runtime.snapshot(task.id).takes.single.id;
    api.take = const ReadAloudTake(
      id: '00000000-0000-4000-8000-000000000002',
      ordinal: 2,
      origin: 'online',
      state: 'authorized',
    );
    await runtime.start(task);
    held.holdSaved = Completer();
    final discarding = runtime.discard(task, first);
    await held.saveEntered.future;
    final nativeStops = capture.stops;
    final stopping = runtime.stop(task);
    await Future<void>.delayed(Duration.zero);
    expect(capture.stops, nativeStops + 1);
    held.holdSaved!.complete();
    await discarding;
    await stopping;
    final a = (await held.read(task.id))!;
    expect(a.takes.first.state, 'discarded');
    expect(a.takes.last.saved, true);
    expect(a.quizEligible, true);
    expect(runtime.snapshot(task.id).requiredTakeId, api.take.id);
  });

  test(
    'bounded gateway still retains uncertain runtime start and upload transport',
    () async {
      runtime.dispose();
      final heldStart = Completer<http.Response>();
      final heldUpload = Completer<http.Response>();
      var startCalls = 0, uploadCalls = 0;
      final requestIds = <String>[];
      final service = RecordingService(
        projectUrl: 'https://project.supabase.co',
        publishableKey: 'public',
        currentUid: () => 'student',
        tokenForUser: (_) async => 'token',
        requestTimeout: const Duration(milliseconds: 2),
        transport: MockClient((request) async {
          switch (request.url.queryParameters['action']) {
            case 'start':
              startCalls++;
              requestIds.add(jsonDecode(request.body)['requestId'] as String);
              return startCalls == 1
                  ? heldStart.future
                  : http.Response(jsonEncode(api.take.toJson()), 200);
            case 'upload':
              uploadCalls++;
              return heldUpload.future;
            default:
              return http.Response(
                jsonEncode(
                  ReadAloudHistory(
                    assignmentId: task.id,
                    mode: 'assessed',
                    takes: [api.take],
                    remainingStarts: 0,
                    requiredTakeId: api.take.id,
                  ).toJson(),
                ),
                200,
              );
          }
        }),
      );
      capture = Capture();
      runtime = ReadAloudRuntime(
        userId: 'student',
        work: work,
        api: GatewayReadAloudApi(service),
        capture: capture,
        playback: Player(),
        isActive: () => true,
        requestTimeout: const Duration(milliseconds: 20),
      );
      await runtime.start(task);
      expect(runtime.snapshot(task.id).errorCode, 'timeout');
      final requestId = (await work.read(task.id))!.requestId;
      await runtime.start(task);
      await runtime.syncNow();
      expect(startCalls, 1);
      expect((await work.read(task.id))!.requestId, requestId);
      heldStart.complete(http.Response(jsonEncode(api.take.toJson()), 200));
      await Future<void>.delayed(Duration.zero);
      await runtime.start(task);
      expect(capture.starts, 1);
      expect(requestIds.toSet(), {requestId});
      await runtime.stop(task);
      final id = runtime.snapshot(task.id).takes.single.id;
      await runtime.submit(task, id);
      await runtime.syncNow();
      expect(uploadCalls, 1);
      await runtime.syncNow();
      expect(uploadCalls, 1);
      expect(await work.readBytes(task.id, id), [1, 2, 3]);
      expect(runtime.snapshot(task.id).pending, true);
      heldUpload.complete(
        http.Response('{"code":"recording-service-unavailable"}', 503),
      );
      await Future<void>.delayed(Duration.zero);
      service.close();
    },
  );

  test('permission denied consumes no authorization', () async {
    capture.permission = false;
    await runtime.start(task);
    expect(api.starts, 0);
    expect(runtime.snapshot(task.id).errorCode, 'microphone-permission');
  });
  test(
    'lost start retries same durable request and never recaptures after restart',
    () async {
      api.loseStart = true;
      await runtime.start(task);
      expect(capture.starts, 0);
      await runtime.start(task);
      expect(api.ids.toSet().length, 1);
      expect(capture.starts, 1);
      await runtime.stop(task, interrupted: true);
      expect(runtime.snapshot(task.id).quizEligible, true);
      runtime.dispose();
      runtime = ReadAloudRuntime(
        userId: 'student',
        work: work,
        api: api,
        capture: Capture(),
        playback: Player(),
        isActive: () => true,
      );
      await runtime.load(task);
      await runtime.start(task);
      expect(api.starts, 3);
      expect(runtime.snapshot(task.id).takes.single.state, 'interrupted');
    },
  );
  test('superseded authorization cannot start microphone', () async {
    api.take = api.take.copyWith(state: 'superseded', superseded: true);
    await runtime.start(task);
    expect(capture.starts, 0);
  });
  test(
    'submitted bytes remain until matching accepted receipt; timeout blocks overlap',
    () async {
      await runtime.start(task);
      await runtime.stop(task);
      final id = runtime.snapshot(task.id).takes.single.id;
      api.pending = Completer();
      await runtime.submit(task, id);
      await runtime.syncNow();
      expect(api.uploads, 1);
      await runtime.syncNow();
      expect(api.uploads, 1);
      expect(runtime.snapshot(task.id).received, false);
      expect(await work.readBytes(task.id, id), [1, 2, 3]);
      api.pending!.complete(
        RecordingReceipt(
          id: 'r',
          assignmentId: task.id,
          takeId: id,
          state: 'accepted',
          bytes: 3,
          durationMs: 1,
          acceptedAt: DateTime.utc(2026),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      await runtime.syncNow();
      expect(runtime.snapshot(task.id).received, true);
      await runtime.removeReceivedCopy(task.id, id);
      expect(await work.hasAudio(task.id, id), false);
      expect(runtime.snapshot(task.id).takes.single.receipt, isNotNull);
    },
  );
  test(
    'offline practice is unverified and limited to three persistent starts',
    () async {
      api.offline = true;
      final practice = taskWithMode('practice');
      for (var i = 0; i < 3; i++) {
        await runtime.start(practice);
        await runtime.stop(practice);
      }
      await runtime.start(practice);
      expect(capture.starts, 3);
      expect(
        runtime.snapshot(practice.id).takes.every((t) => t.origin == 'offline'),
        true,
      );
      expect(runtime.snapshot(practice.id).errorCode, 'take-limit');
    },
  );
  test(
    'scope isolation uses private paths and refuses arbitrary take names',
    () async {
      await runtime.start(task);
      await runtime.stop(task);
      final other = AudioWork(
        scope: 'project/other',
        directory: () async => dir,
      );
      expect(await other.list(), isEmpty);
      await expectLater(
        work.capturePath(task.id, '../../outside'),
        throwsArgumentError,
      );
    },
  );
  test(
    'failed metadata save never begins microphone or quiz eligibility',
    () async {
      runtime.dispose();
      final failing = FailingWork(
        scope: 'project/student',
        directory: () async => dir,
      )..failStarted = true;
      runtime = ReadAloudRuntime(
        userId: 'student',
        work: failing,
        api: api,
        capture: capture = Capture(),
        playback: Player(),
        isActive: () => true,
      );
      await runtime.start(task);
      expect(capture.starts, 0);
      expect(runtime.snapshot(task.id).quizEligible, false);
      expect(runtime.snapshot(task.id).errorCode, 'local-save');
    },
  );
  test('receipt persistence failure keeps immutable audio pending', () async {
    runtime.dispose();
    final failing = FailingWork(
      scope: 'project/student',
      directory: () async => dir,
    );
    runtime = ReadAloudRuntime(
      userId: 'student',
      work: failing,
      api: api,
      capture: capture = Capture(),
      playback: Player(),
      isActive: () => true,
    );
    await runtime.start(task);
    await runtime.stop(task);
    final id = runtime.snapshot(task.id).takes.single.id;
    failing.failReceipt = true;
    await runtime.submit(task, id);
    await runtime.syncNow();
    expect(runtime.snapshot(task.id).received, false);
    expect(await failing.readBytes(task.id, id), [1, 2, 3]);
    await expectLater(
      runtime.removeReceivedCopy(task.id, id),
      throwsStateError,
    );
    expect(runtime.snapshot(task.id).takes.single.saved, true);
    failing.failReceipt = false;
    await runtime.syncNow();
    expect(runtime.snapshot(task.id).received, true);
  });
  test(
    'interruption ends capture and preserves durable usable candidate',
    () async {
      await runtime.start(task);
      capture.interrupts.add(null);
      await Future<void>.delayed(Duration.zero);
      await runtime.stopCapture();
      expect(runtime.recording, false);
      expect(runtime.snapshot(task.id).quizEligible, true);
      expect(runtime.snapshot(task.id).takes.single.state, 'interrupted');
    },
  );
  test('recover killed capture once without starting microphone', () async {
    await runtime.start(task);
    await File(capture.path!).writeAsBytes([1, 2, 3], flush: true);
    runtime.dispose();
    capture = Capture();
    runtime = ReadAloudRuntime(
      userId: 'student',
      work: work,
      api: api,
      capture: capture,
      playback: Player(),
      isActive: () => true,
    );
    await runtime.load(task);
    expect(capture.starts, 0);
    expect(runtime.snapshot(task.id).takes.single.state, 'interrupted');
    expect(runtime.snapshot(task.id).quizEligible, true);
  });
  test('pending receipt and wrong take receipt never mark received', () async {
    await runtime.start(task);
    await runtime.stop(task);
    final id = runtime.snapshot(task.id).takes.single.id;
    api.pending = Completer()
      ..complete(
        RecordingReceipt(
          id: 'r',
          assignmentId: task.id,
          takeId: id,
          state: 'pending',
          bytes: 3,
          durationMs: 1,
        ),
      );
    await runtime.submit(task, id);
    await runtime.syncNow();
    expect(runtime.snapshot(task.id).received, false);
    api.pending = Completer()
      ..complete(
        RecordingReceipt(
          id: 'r',
          assignmentId: task.id,
          takeId: 'other',
          state: 'accepted',
          bytes: 3,
          durationMs: 1,
          acceptedAt: DateTime.utc(2026),
        ),
      );
    await runtime.syncNow();
    expect(runtime.snapshot(task.id).received, false);
    expect(await work.hasAudio(task.id, id), true);
  });
  test(
    'remote accepted practice final preserves local candidate across restart',
    () async {
      final p = taskWithMode('practice');
      api.offline = true;
      await runtime.start(p);
      await runtime.stop(p);
      final local = runtime.snapshot(p.id).takes.single;
      final bytes = await work.readBytes(p.id, local.id);
      api.take = ReadAloudTake(
        id: '00000000-0000-4000-8000-000000000002',
        ordinal: 2,
        origin: 'online',
        state: 'received',
        receipt: RecordingReceipt(
          id: 'remote',
          assignmentId: p.id,
          takeId: '00000000-0000-4000-8000-000000000002',
          state: 'deleted',
          bytes: 3,
          durationMs: 1,
          acceptedAt: DateTime.utc(2026),
        ),
      );
      api.offline = false;
      await runtime.load(p);
      expect(runtime.snapshot(p.id).requiredTakeId, api.take.id);
      expect(runtime.snapshot(p.id).received, true);
      expect(runtime.snapshot(p.id).quizEligible, true);
      await runtime.submit(p, local.id);
      expect(runtime.snapshot(p.id).takes.single.submitted, false);
      expect(await work.readBytes(p.id, local.id), bytes);
      runtime.dispose();
      runtime = ReadAloudRuntime(
        userId: 'student',
        work: work,
        api: api,
        capture: capture = Capture(),
        playback: Player(),
        isActive: () => true,
      );
      await runtime.load(p);
      expect(runtime.snapshot(p.id).requiredTakeId, api.take.id);
      expect(runtime.snapshot(p.id).received, true);
      expect(runtime.snapshot(p.id).takes.single.received, false);
      expect(await work.readBytes(p.id, local.id), bytes);
    },
  );

  test(
    'offline imports acknowledge events and idle foreground makes no calls',
    () async {
      final p = taskWithMode('practice');
      api.offline = true;
      await runtime.start(p);
      await runtime.stop(p);
      api.offline = false;
      await runtime.syncNow();
      final saved = (await work.read(p.id))!.takes.single;
      expect(saved.sentSequence, saved.take.events.length);
      final histories = api.histories;
      final imports = api.eventCounts.length;
      runtime.setForeground(false);
      runtime.setForeground(true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(api.histories, histories);
      expect(api.eventCounts.length, imports);
    },
  );

  test(
    'queued practice conflicts preserve bytes without competing upload',
    () async {
      final p = taskWithMode('practice');
      api.offline = true;
      await runtime.start(p);
      await runtime.stop(p);
      final local = runtime.snapshot(p.id).takes.single;
      await runtime.submit(p, local.id);
      final bytes = await work.readBytes(p.id, local.id);
      api.take = ReadAloudTake(
        id: '00000000-0000-4000-8000-000000000002',
        ordinal: 2,
        origin: 'online',
        state: 'received',
        receipt: RecordingReceipt(
          id: 'r',
          assignmentId: p.id,
          takeId: '00000000-0000-4000-8000-000000000002',
          state: 'accepted',
          bytes: 3,
          durationMs: 1,
          acceptedAt: DateTime.utc(2026),
        ),
      );
      api.offline = false;
      await runtime.load(p);
      await runtime.syncNow();
      expect(runtime.snapshot(p.id).practiceConflict, true);
      expect(runtime.snapshot(p.id).requiredTakeId, api.take.id);
      expect(runtime.snapshot(p.id).takes.single.submitted, true);
      expect(runtime.snapshot(p.id).takes.single.received, false);
      expect(api.uploads, 0);
      expect(await work.readBytes(p.id, local.id), bytes);
      final stored = (await work.read(p.id))!;
      expect(stored.selectedTakeId, local.id);
      expect(stored.takes.single.hash, local.hash);
      expect(stored.takes.single.take.events, isNotEmpty);
      runtime.dispose();
      runtime = ReadAloudRuntime(
        userId: 'student',
        work: work,
        api: api,
        capture: capture = Capture(),
        playback: Player(),
        isActive: () => true,
      );
      await runtime.load(p);
      await runtime.syncNow();
      expect(runtime.snapshot(p.id).received, true);
      expect(runtime.snapshot(p.id).takes.single.submitted, true);
      expect(runtime.snapshot(p.id).takes.single.received, false);
      expect(api.uploads, 0);
      expect(await work.readBytes(p.id, local.id), bytes);
    },
  );

  test(
    'failed import retries idempotently and newly selected event imports',
    () async {
      final p = taskWithMode('practice');
      api.offline = true;
      await runtime.start(p);
      await runtime.stop(p);
      final first = runtime.snapshot(p.id).takes.first.id;
      await runtime.start(p);
      await runtime.stop(p);
      api.offline = false;
      api.failImport = true;
      await runtime.syncNow();
      expect((await work.read(p.id))!.takes.first.sentSequence, 0);
      final failed = List<int>.of(api.eventCounts);
      final failedHistories = api.histories;
      runtime.setForeground(false);
      runtime.setForeground(true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(api.histories, failedHistories);
      expect(api.eventCounts, failed);
      api.failImport = false;
      await runtime.syncNow();
      expect(api.eventCounts.skip(failed.length), failed);
      await runtime.select(p, first);
      final before = api.eventCounts.length;
      await runtime.syncNow();
      expect(api.eventCounts.length, before + 1);
      final local = (await work.read(p.id))!.takes.first;
      expect(local.sentSequence, local.take.events.length);
    },
  );

  test('practice selected earlier take receipt satisfies completion', () async {
    api.offline = true;
    final p = taskWithMode('practice');
    await runtime.start(p);
    await runtime.stop(p);
    final first = runtime.snapshot(p.id).takes.first.id;
    await runtime.start(p);
    await runtime.stop(p);
    await runtime.select(p, first);
    api.offline = false;
    await runtime.submit(p, first);
    await runtime.syncNow();
    expect(runtime.snapshot(p.id).received, true);
    expect(runtime.snapshot(p.id).requiredTakeId, first);
  });
  test(
    'teacher temporary download cleaned independently of unsent student files',
    () async {
      await runtime.start(task);
      await runtime.stop(task);
      final id = runtime.snapshot(task.id).takes.single.id;
      final path = await runtime.downloadForPlayback(task.id, id);
      expect(await File(path).exists(), true);
      await runtime.clearPlayback();
      expect(await File(path).exists(), false);
      expect(await work.hasAudio(task.id, id), true);
    },
  );

  test(
    'local stop-save failure is recoverable without another capture',
    () async {
      runtime.dispose();
      final failing = FailingWork(
        scope: 'project/student',
        directory: () async => dir,
      );
      runtime = ReadAloudRuntime(
        userId: 'student',
        work: failing,
        api: api,
        capture: capture = Capture(),
        playback: Player(),
        isActive: () => true,
      );
      await runtime.start(task);
      failing.failSaved = true;
      await runtime.stop(task);
      expect(runtime.snapshot(task.id).quizEligible, false);
      runtime.dispose();
      failing.failSaved = false;
      runtime = ReadAloudRuntime(
        userId: 'student',
        work: failing,
        api: api,
        capture: Capture(),
        playback: Player(),
        isActive: () => true,
      );
      await runtime.load(task);
      expect(runtime.snapshot(task.id).quizEligible, true);
    },
  );
  test(
    'remote accepted practice receipt restores durable quiz evidence on another device',
    () async {
      final p = taskWithMode('practice');
      api.take = api.take.copyWith(
        state: 'received',
        receipt: RecordingReceipt(
          id: 'r',
          assignmentId: p.id,
          takeId: api.take.id,
          state: 'accepted',
          bytes: 3,
          durationMs: 1,
          acceptedAt: DateTime.utc(2026),
        ),
      );
      await runtime.load(p);
      expect(runtime.snapshot(p.id).quizEligible, true);
      expect(runtime.snapshot(p.id).received, true);
    },
  );
  test(
    'uncertain start keeps one network flight and later superseded response never captures',
    () async {
      api.pendingStart = Completer();
      await runtime.start(task);
      expect(runtime.snapshot(task.id).errorCode, 'timeout');
      await runtime.start(task);
      expect(api.starts, 1);
      api.take = api.take.copyWith(state: 'superseded', superseded: true);
      api.pendingStart!.complete(api.take);
      await Future<void>.delayed(Duration.zero);
      await runtime.start(task);
      expect(capture.starts, 0);
      expect(api.ids.toSet().length, 1);
    },
  );
  test(
    'account change rejects delayed authorization and isolates saved request',
    () async {
      runtime.dispose();
      var active = true;
      capture = Capture();
      runtime = ReadAloudRuntime(
        userId: 'student',
        work: work,
        api: api,
        capture: capture,
        playback: Player(),
        isActive: () => active,
      );
      api.pendingStart = Completer();
      final starting = runtime.start(task);
      while (api.starts == 0) {
        await Future<void>.delayed(Duration.zero);
      }
      active = false;
      api.pendingStart!.complete(api.take);
      await starting;
      expect(capture.starts, 0);
      expect((await work.read(task.id))!.requestId, isNotNull);
    },
  );
  test(
    'overlarge captured file cannot become quiz evidence or submitted payload',
    () async {
      capture.payload = List.filled(2000001, 1);
      await runtime.start(task);
      await runtime.stop(task);
      expect(runtime.snapshot(task.id).quizEligible, false);
      expect(runtime.snapshot(task.id).errorCode, 'file-too-large');
      expect(runtime.snapshot(task.id).takes.single.saved, false);
    },
  );
  test('179 second timer ends capture before server ceiling', () async {
    runtime.dispose();
    var now = DateTime.utc(2026);
    capture = Capture();
    runtime = ReadAloudRuntime(
      userId: 'student',
      work: work,
      api: api,
      capture: capture,
      playback: Player(),
      isActive: () => true,
      clock: () => now,
    );
    await runtime.start(task);
    now = now.add(const Duration(seconds: 179));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await runtime.stopCapture();
    expect(runtime.recording, false);
    expect(runtime.snapshot(task.id).takes.single.durationMs, 179000);
  });

  test(
    'starting assessed retake changes required audio and preserves quiz evidence',
    () async {
      await runtime.load(task);
      await runtime.start(task);
      await runtime.stop(task);
      final first = runtime.snapshot(task.id).takes.single.id;
      await runtime.submit(task, first);
      await runtime.syncNow();
      expect(runtime.snapshot(task.id).received, true);
      const next = '00000000-0000-4000-8000-000000000002';
      api.take = const ReadAloudTake(
        id: next,
        ordinal: 2,
        origin: 'online',
        state: 'authorized',
      );
      await runtime.start(task);
      expect(runtime.snapshot(task.id).requiredTakeId, next);
      expect(runtime.snapshot(task.id).received, false);
      expect(runtime.snapshot(task.id).quizEligible, true);
      await runtime.stop(task);
    },
  );

  test('explicit claim denial cannot become offline practice', () async {
    api.startFailure = 'recording-auth-required';
    await runtime.start(taskWithMode('practice'));
    expect(capture.starts, 0);
    expect(runtime.snapshot(task.id).errorCode, 'recording-auth-required');
    expect(
      runtime.snapshot(task.id).errorMessage,
      contains('unavailable for this account'),
    );
  });
  test(
    'scope loss stops native capture without writing another account',
    () async {
      runtime.dispose();
      var active = true;
      capture = Capture();
      runtime = ReadAloudRuntime(
        userId: 'student',
        work: work,
        api: api,
        capture: capture,
        playback: Player(),
        isActive: () => active,
      );
      await runtime.start(task);
      active = false;
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(capture.stops, greaterThan(0));
      expect(runtime.recording, false);
    },
  );
  test('discarded practice candidate cannot be submitted', () async {
    api.offline = true;
    final p = taskWithMode('practice');
    await runtime.start(p);
    await runtime.stop(p);
    final id = runtime.snapshot(p.id).takes.single.id;
    await runtime.discard(p, id);
    await runtime.submit(p, id);
    expect(runtime.snapshot(p.id).takes.single.submitted, false);
    expect(runtime.snapshot(p.id).selectedTakeId, isNull);
  });
  test(
    'late old queued acceptance cannot satisfy newer server-required ordinal',
    () async {
      await runtime.start(task);
      await runtime.stop(task);
      final old = runtime.snapshot(task.id).takes.single.id;
      api.pending = Completer();
      await runtime.submit(task, old);
      await runtime.syncNow();
      const next = '00000000-0000-4000-8000-000000000002';
      api.take = const ReadAloudTake(
        id: next,
        ordinal: 2,
        origin: 'online',
        state: 'authorized',
      );
      api.pending!.complete(
        RecordingReceipt(
          id: 'r',
          assignmentId: task.id,
          takeId: old,
          state: 'accepted',
          bytes: 3,
          durationMs: 1,
          acceptedAt: DateTime.utc(2026),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      await runtime.syncNow();
      expect(runtime.snapshot(task.id).requiredTakeId, next);
      expect(runtime.snapshot(task.id).received, false);
    },
  );
  test(
    'new same-account runtime reads after older in-flight atomic metadata write',
    () async {
      final blocked = Completer<Directory>();
      final first = AudioWork(
        scope: 'serial/account',
        directory: () => blocked.future,
      );
      final second = AudioWork(
        scope: 'serial/account',
        directory: () async => dir,
      );
      final saving = first.save(AudioAssignment(task: task));
      var readCompleted = false;
      final reading = second.read(task.id).then((value) {
        readCompleted = true;
        return value;
      });
      await Future<void>.delayed(Duration.zero);
      expect(readCompleted, false);
      blocked.complete(dir);
      await saving;
      expect(await reading, isNotNull);
    },
  );
  test(
    'leaving reader cancels pending authorization before native capture',
    () async {
      api.pendingStart = Completer();
      final starting = runtime.start(task);
      while (api.starts == 0) {
        await Future<void>.delayed(Duration.zero);
      }
      final stopping = runtime.stopCapture();
      api.pendingStart!.complete(api.take);
      await starting;
      await stopping;
      expect(capture.starts, 0);
      expect((await work.read(task.id))!.requestId, isNotNull);
    },
  );
  test(
    'backgrounding during authorization never starts native capture',
    () async {
      api.pendingStart = Completer();
      final starting = runtime.start(task);
      while (api.starts == 0) {
        await Future<void>.delayed(Duration.zero);
      }
      runtime.setForeground(false);
      api.pendingStart!.complete(api.take);
      await starting;
      await runtime.stopCapture();
      expect(capture.starts, 0);
    },
  );
  test(
    'stop returns while an authorization response is still pending',
    () async {
      runtime.dispose();
      capture = Capture();
      runtime = ReadAloudRuntime(
        userId: 'student',
        work: work,
        api: api,
        capture: capture,
        playback: Player(),
        isActive: () => true,
      );
      api.pendingStart = Completer();
      final starting = runtime.start(task);
      while (api.starts == 0) {
        await Future<void>.delayed(Duration.zero);
      }
      try {
        await expectLater(
          runtime.stopCapture().timeout(const Duration(milliseconds: 50)),
          completes,
        );
      } finally {
        api.pendingStart!.complete(api.take);
        await starting;
      }
      expect(capture.starts, 0);
    },
  );
  test(
    'leaving review rejects a late download without retaining temporary file',
    () async {
      api.pendingDownload = Completer();
      final downloading = runtime.downloadForPlayback(task.id, api.take.id);
      final expected = expectLater(
        downloading,
        throwsA(isA<RecordingFailure>()),
      );
      await Future<void>.delayed(Duration.zero);
      await runtime.clearPlayback();
      api.pendingDownload!.complete(Uint8List.fromList([1, 2, 3]));
      await expected;
      final files = await dir
          .list(recursive: true)
          .where((f) => f is File && f.path.contains('/playback/'))
          .toList();
      expect(files, isEmpty);
    },
  );
}
