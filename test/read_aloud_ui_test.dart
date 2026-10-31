import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/audio_work.dart';
import 'package:reading_practice/core_widgets.dart';
import 'package:reading_practice/demo_repository.dart';
import 'package:reading_practice/domain.dart';
import 'package:reading_practice/local_work.dart';
import 'package:reading_practice/outbox_scope.dart';
import 'package:reading_practice/outbox_screen.dart';
import 'package:reading_practice/read_aloud_api.dart';
import 'package:reading_practice/read_aloud_panel.dart';
import 'package:reading_practice/read_aloud_runtime.dart';
import 'package:reading_practice/read_aloud_saved_screen.dart';
import 'package:reading_practice/read_aloud_scope.dart';
import 'package:reading_practice/recording_review_screen.dart';
import 'package:reading_practice/recording_service.dart';
import 'package:reading_practice/screens.dart';
import 'read_aloud_runtime_test.dart'
    show Api, Capture, Player, FailingWork, taskWithMode;

class UiRepository extends DemoRepository {
  UiRepository(this.session, this.activity);
  final WorkSession session;
  ReadingTask activity;
  bool cloudError = false;
  Completer<List<ReadingTask>>? heldTasks;
  String? assignedMode;
  int quizSends = 0;
  @override
  Future<ReadingResult> submit(
    ReadingTask task,
    List<int> answers,
    String submissionId,
  ) async {
    quizSends++;
    return quizResult();
  }

  List<ReadingResult> grades = [];
  @override
  bool get isDemo => false;
  @override
  WorkSession get localWork => session;
  @override
  WorkSession get downloadedWork => session;
  @override
  Future<List<ReadingTask>> tasks() async {
    if (cloudError) throw StateError('offline');
    return heldTasks?.future ?? [activity];
  }

  @override
  Future<List<ReadingResult>> results() async => grades;
  @override
  Future<void> assign(
    String materialId,
    String classId, {
    String? studentId,
    DateTime? dueAt,
    String? readAloudMode,
  }) async {
    assignedMode = readAloudMode;
  }
}

class UiApi extends Api implements LegacyReadAloudApi {
  UiApi(this.mode);
  final String mode;
  int remaining = 1;
  final grants = <String>[];
  final callers = <String>[];
  String? reviewed;
  bool grantTimeout = false;
  int downloads = 0, legacyDownloads = 0;
  RecordingReceipt? legacy;
  Completer<void>? heldHistory, heldLegacy;
  @override
  Future<ReadAloudHistory> history({
    required String userId,
    required String assignmentId,
  }) async {
    histories++;
    await heldHistory?.future;
    if (offline) throw const RecordingFailure('recording-service-unavailable');
    return ReadAloudHistory(
      assignmentId: assignmentId,
      mode: mode,
      takes: legacy == null ? [take] : [],
      remainingStarts: remaining,
      requiredTakeId: legacy == null ? take.id : null,
      currentFinalTakeId: take.received ? take.id : null,
      legacyReceipt: legacy,
    );
  }

  @override
  Future<ReadAloudHistory> grantRetry({
    required String userId,
    required String assignmentId,
    required String requestId,
  }) async {
    callers.add(userId);
    grants.add(requestId);
    if (grantTimeout) throw const RecordingFailure('timeout');
    remaining = 1;
    return history(userId: userId, assignmentId: assignmentId);
  }

  @override
  Future<ReadAloudHistory> review({
    required String userId,
    required String assignmentId,
    required String takeId,
    required String feedback,
  }) async {
    callers.add(userId);
    reviewed = feedback;
    take = ReadAloudTake(
      id: take.id,
      ordinal: take.ordinal,
      origin: take.origin,
      state: take.state,
      receipt: take.receipt,
      feedback: feedback,
      reviewedAt: DateTime.now(),
    );
    return history(userId: userId, assignmentId: assignmentId);
  }

  @override
  Future<Uint8List> download({
    required String userId,
    required String assignmentId,
    required String takeId,
  }) async {
    callers.add(userId);
    downloads++;
    return super.download(
      userId: userId,
      assignmentId: assignmentId,
      takeId: takeId,
    );
  }

  @override
  Future<RecordingReceipt?> statusLegacy({
    required String userId,
    required String assignmentId,
  }) async {
    callers.add(userId);
    await heldLegacy?.future;
    return legacy;
  }

  @override
  Future<Uint8List> downloadLegacy({
    required String userId,
    required String assignmentId,
  }) async {
    callers.add(userId);
    legacyDownloads++;
    return Uint8List.fromList([1, 2, 3]);
  }
}

class UiCapture extends Capture {
  @override
  Future<String?> stop() async {
    final result = await super.stop();
    path = null;
    return result;
  }
}

class UiPlayer extends Player {
  int plays = 0, pauses = 0, stops = 0;
  String? path;
  @override
  Future<void> play(String path) async {
    plays++;
    this.path = path;
  }

  @override
  Future<void> pause() async {
    pauses++;
  }

  @override
  Future<void> stop() async {
    stops++;
  }
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 24; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    await tester.pump();
  }
  for (
    var i = 0;
    i < 80 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
    i++
  ) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      250,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.runAsync(() => tester.tap(finder));
  await settle(tester);
}

RecordingReceipt receipt(String id, {bool expired = false}) => RecordingReceipt(
  id: 'file',
  assignmentId: 'activity',
  takeId: id,
  state: expired ? 'deleted' : 'accepted',
  bytes: 3,
  durationMs: 1000,
  acceptedAt: DateTime.utc(2026),
  expiresAt: expired
      ? DateTime.utc(2026)
      : DateTime.now().add(const Duration(days: 5)),
  expiringSoon: !expired,
);
ReadingResult quizResult() => ReadingResult(
  id: 'quiz',
  assignmentId: 'activity',
  studentId: 'student',
  title: 'Read',
  correct: 1,
  total: 1,
  skills: const {},
  feedback: const [],
  attemptNumber: 1,
  createdAt: DateTime.now(),
);

void main() {
  late Directory dir;
  late UiRepository repo;
  late UiApi api;
  late Capture capture;
  late UiPlayer player;
  late ReadAloudRuntime runtime;
  Future<void> setup({
    String? mode = 'assessed',
    String userId = 'student',
    AudioWork? work,
  }) async {
    dir = await Directory.systemTemp.createTemp('read-aloud-ui');
    repo = UiRepository(
      FileWorkStore(
        directory: () async => dir,
      ).forAccount('project:$userId:${dir.path}'),
      taskWithMode(mode ?? 'assessed'),
    );
    if (mode == null) {
      repo.activity = ReadingTask(
        'activity',
        repo.activity.material,
        'student',
      );
    }
    api = UiApi(mode ?? 'legacy');
    capture = UiCapture();
    player = UiPlayer();
    configureReadAloud(
      repo,
      (_, user) => ReadAloudRuntime(
        userId: user.id,
        work:
            work ??
            AudioWork(
              scope: 'project:$userId:${dir.path}',
              directory: () async => dir,
            ),
        api: api,
        capture: capture,
        playback: player,
        isActive: () => true,
      ),
    );
    runtime = attachReadAloud(
      repo,
      ReaderUser(
        userId,
        'Alex',
        userId == 'teacher' ? UserRole.teacher : UserRole.student,
      ),
    )!;
    await runtime.restore();
    await runtime.load(repo.activity);
  }

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    await tester.runAsync(() => detachReadAloud(repo, runtime));
    await tester.runAsync(() => dir.delete(recursive: true));
  }

  Widget reader({bool narrow = false}) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(
        size: narrow ? const Size(320, 800) : const Size(800, 600),
        textScaler: TextScaler.linear(narrow ? 2 : 1),
      ),
      child: ReadingScreen(task: repo.activity, repository: repo),
    ),
  );
  Widget review() => MaterialApp(
    home: RecordingReviewScreen(
      repository: repo,
      task: repo.activity,
      studentName: 'Alex',
    ),
  );

  testWidgets(
    'assignment switch defaults off and sends immutable assessed or practice mode',
    (tester) async {
      await tester.runAsync(() => setup());
      Future<void> show() => tester.pumpWidget(
        MaterialApp(
          home: AssignmentDialog(
            repository: repo,
            material: repo.activity.material,
            classes: const [
              ClassRoom('c', 'Class', 'CODE', ['student']),
            ],
          ),
        ),
      );
      await show();
      expect(find.text('Assessed'), findsNothing);
      await tap(tester, find.text('Read aloud'));
      expect(find.text('Assessed'), findsOneWidget);
      await tap(tester, find.widgetWithText(FilledButton, 'Assign reading'));
      expect(repo.assignedMode, 'assessed');
      await tester.pumpWidget(const SizedBox());
      await show();
      await tap(tester, find.text('Read aloud'));
      await tap(tester, find.text('Assessed'));
      await tap(tester, find.text('Practice').last);
      await tap(tester, find.widgetWithText(FilledButton, 'Assign reading'));
      expect(repo.assignedMode, 'practice');
      await cleanup(tester);
    },
  );
  testWidgets('quiz-only reader leaves microphone and gate unchanged', (
    tester,
  ) async {
    await tester.runAsync(() => setup());
    repo.activity = ReadingTask('activity', repo.activity.material, 'student');
    await tester.pumpWidget(reader());
    await settle(tester);
    expect(find.byType(ReadAloudPanel), findsNothing);
    await tap(tester, find.text('Start quiz'));
    expect(find.byType(QuizScreen), findsOneWidget);
    expect(capture.starts, 0);
    await cleanup(tester);
  });
  testWidgets(
    'durable save gates first quiz and Stop completes before quiz push',
    (tester) async {
      await tester.runAsync(() => setup());
      await tester.pumpWidget(reader());
      await settle(tester);
      await tester.scrollUntilVisible(
        find.text('Start quiz'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Start quiz'),
            )
            .onPressed,
        isNull,
      );
      await tap(tester, find.text('Start recording'));
      expect(capture.starts, 1);
      expect(find.text('Text'), findsOneWidget);
      expect(find.textContaining('/ 2:59'), findsOneWidget);
      await tap(tester, find.text('Stop'));
      expect(runtime.snapshot('activity').quizEligible, isTrue);
      api.take = const ReadAloudTake(
        id: '00000000-0000-4000-8000-000000000002',
        ordinal: 2,
        origin: 'online',
        state: 'authorized',
      );
      await tester.runAsync(() => runtime.start(repo.activity));
      await tester.pump();
      expect(runtime.recording, isTrue);
      await tap(tester, find.text('Start quiz'));
      expect(capture.stops, greaterThanOrEqualTo(2));
      expect(runtime.recording, isFalse);
      expect(find.byType(QuizScreen), findsOneWidget);
      await cleanup(tester);
    },
  );
  testWidgets('permission denied and interrupted take remain visible', (
    tester,
  ) async {
    await tester.runAsync(() => setup());
    capture.permission = false;
    await tester.pumpWidget(reader());
    await settle(tester);
    await tap(tester, find.text('Start recording'));
    expect(find.textContaining('Allow microphone access'), findsOneWidget);
    expect(capture.starts, 0);
    capture.permission = true;
    await tap(tester, find.text('Start recording'));
    await tester.runAsync(() async {
      capture.interrupts.add(null);
      await Future<void>.delayed(const Duration(milliseconds: 30));
    });
    await settle(tester);
    expect(find.textContaining('Interrupted'), findsWidgets);
    expect(runtime.snapshot('activity').quizEligible, isTrue);
    await cleanup(tester);
  });
  testWidgets('failed local candidate save cannot unlock quiz', (tester) async {
    final temp = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('read-aloud-fail'),
    ))!;
    final work = (await tester.runAsync(
      () async =>
          FailingWork(scope: 'project:student', directory: () async => temp)
            ..failSaved = true,
    ))!;
    await tester.runAsync(() => setup(work: work));
    await tester.pumpWidget(reader());
    await settle(tester);
    await tap(tester, find.text('Start recording'));
    await tap(tester, find.text('Stop'));
    await tester.scrollUntilVisible(
      find.text('Start quiz'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Start quiz'))
          .onPressed,
      isNull,
    );
    expect(find.textContaining('Could not save this recording'), findsWidgets);
    await cleanup(tester);
    await tester.runAsync(() => temp.delete(recursive: true));
  });
  testWidgets(
    'practice options confirm discard and show offline unverified history at 320px 200 percent',
    (tester) async {
      await tester.runAsync(() => setup(mode: 'practice'));
      api.offline = true;
      // The runtime predicate is deliberately injected at the production factory boundary.
      await tester.runAsync(() => detachReadAloud(repo, runtime));
      configureReadAloud(
        repo,
        (_, user) => ReadAloudRuntime(
          userId: user.id,
          work: AudioWork(
            scope: 'project:student:${dir.path}',
            directory: () async => dir,
          ),
          api: api,
          capture: capture = UiCapture(),
          playback: player = UiPlayer(),
          isActive: () => true,
          offlinePracticeAllowed: (_) async => true,
        ),
      );
      runtime = (await tester.runAsync(
        () async => attachReadAloud(
          repo,
          const ReaderUser('student', 'Alex', UserRole.student),
        )!,
      ))!;
      await tester.runAsync(() => runtime.load(repo.activity));
      tester.view.physicalSize = const Size(320, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(reader(narrow: true));
      await settle(tester);
      expect(
        find.textContaining(
          'Your assigned teacher can listen. Received audio expires after 30 days.',
        ),
        findsOneWidget,
      );
      await tap(tester, find.text('Start recording'));
      await tap(tester, find.text('Stop'));
      await tap(tester, find.text('Recording details'));
      expect(find.textContaining('Unverified'), findsWidgets);
      await tap(tester, find.text('Discard'));
      expect(find.text('Discard this take?'), findsOneWidget);
      await tap(tester, find.text('Cancel'));
      expect(runtime.snapshot('activity').takes.single.saved, isTrue);
      await tap(tester, find.text('Submit recording'));
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Start recording'),
            )
            .onPressed,
        isNull,
      );
      expect(tester.takeException(), isNull);
      await cleanup(tester);
    },
  );
  testWidgets(
    'remote practice final controls playback while local take is preserved',
    (tester) async {
      await tester.runAsync(() => setup(mode: 'practice'));
      await tester.runAsync(() async {
        await runtime.start(repo.activity);
        await runtime.stop(repo.activity);
      });
      final local = runtime.snapshot('activity').takes.single.id;
      api.take = ReadAloudTake(
        id: '00000000-0000-4000-8000-000000000002',
        ordinal: 2,
        origin: 'online',
        state: 'received',
        receipt: receipt('00000000-0000-4000-8000-000000000002'),
      );
      await tester.runAsync(() => runtime.load(repo.activity));
      await tester.pumpWidget(reader());
      await settle(tester);
      expect(find.text('Recording received'), findsOneWidget);
      expect(
        find.textContaining('Your local recording was kept'),
        findsOneWidget,
      );
      expect(find.text('Submit recording'), findsNothing);
      await tap(tester, find.text('Recording details'));
      await tap(tester, find.text('Listen'));
      expect(api.downloads, 1);
      expect(player.plays, 1);
      expect(runtime.snapshot('activity').takes.single.id, local);
      await cleanup(tester);
    },
  );
  testWidgets('Home displays quiz results while recording history is delayed', (
    tester,
  ) async {
    await tester.runAsync(() => setup());
    repo.grades = [quizResult()];
    final previous = api.histories;
    api.heldHistory = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          repository: repo,
          user: const ReaderUser('student', 'Alex', UserRole.student),
        ),
      ),
    );
    for (var i = 0; i < 30 && api.histories == previous; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump();
    }
    expect(api.histories, greaterThan(previous));
    expect(find.text('Open activity'), findsOneWidget);
    expect(find.textContaining('Recording status unknown'), findsWidgets);
    expect(find.text('Completed'), findsNothing);
    api.heldHistory!.complete();
    await settle(tester);
    expect(find.textContaining('Recording pending'), findsWidgets);
    await cleanup(tester);
  });
  testWidgets(
    'teacher quiz-only progress displays while legacy status is delayed',
    (tester) async {
      await tester.runAsync(() => setup(userId: 'teacher', mode: null));
      repo.grades = [quizResult()];
      final previous = api.callers.length;
      api.heldLegacy = Completer<void>();
      await tester.pumpWidget(
        MaterialApp(
          home: StudentDetailScreen(
            repository: repo,
            studentId: 'student',
            name: 'Alex',
            classes: const [],
            materials: const [],
          ),
        ),
      );
      for (var i = 0; i < 30 && api.callers.length == previous; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump();
      }
      expect(api.callers.length, greaterThan(previous));
      expect(find.text('Student progress'), findsOneWidget);
      expect(find.text('Score history'), findsOneWidget);
      await tester.drag(find.byType(ListView).last, const Offset(0, -1200));
      await tester.pump();
      expect(find.textContaining('Recording status unknown'), findsWidgets);
      expect(find.text('No read-aloud activities assigned.'), findsNothing);
      api.heldLegacy!.complete();
      await settle(tester);
      expect(find.text('No read-aloud activities assigned.'), findsOneWidget);
      await cleanup(tester);
    },
  );
  testWidgets(
    'Home keeps quiz result accessible while required recording is pending',
    (tester) async {
      await tester.runAsync(() => setup());
      repo.grades = [quizResult()];
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            repository: repo,
            user: const ReaderUser('student', 'Alex', UserRole.student),
          ),
        ),
      );
      await settle(tester);
      expect(find.textContaining('Recording pending'), findsWidgets);
      await tap(tester, find.text('Open activity'));
      await tester.scrollUntilVisible(
        find.text('View quiz result'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('View quiz result'), findsOneWidget);
      await tap(tester, find.text('View quiz result'));
      expect(find.byType(ResultScreen), findsOneWidget);
      await cleanup(tester);
    },
  );
  testWidgets(
    'Home refresh exposes Retake pending without erasing quiz result',
    (tester) async {
      await tester.runAsync(() => setup());
      repo.grades = [quizResult()];
      final old = api.take.copyWith(
        state: 'received',
        receipt: receipt(api.take.id),
      );
      await tester.runAsync(
        () => runtime.work.save(
          AudioAssignment(
            task: repo.activity,
            takes: [LocalAudioTake(take: old, saved: false)],
            quizEligible: true,
          ),
        ),
      );
      api.take = const ReadAloudTake(
        id: '00000000-0000-4000-8000-000000000002',
        ordinal: 2,
        origin: 'online',
        state: 'started',
      );
      await tester.runAsync(() => detachReadAloud(repo, runtime));
      runtime = (await tester.runAsync(
        () async => attachReadAloud(
          repo,
          const ReaderUser('student', 'Alex', UserRole.student),
        )!,
      ))!;
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            repository: repo,
            user: const ReaderUser('student', 'Alex', UserRole.student),
          ),
        ),
      );
      await settle(tester);
      for (
        var i = 0;
        i < 50 && find.textContaining('Retake pending').evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump();
      }
      expect(find.textContaining('Retake pending'), findsWidgets);
      expect(repo.grades.single.id, 'quiz');
      await tap(tester, find.text('Open activity'));
      await tap(tester, find.text('View quiz result'));
      expect(find.byType(ResultScreen), findsOneWidget);
      await cleanup(tester);
    },
  );
  testWidgets('account replacement ignores an older Home refresh', (
    tester,
  ) async {
    await tester.runAsync(() => setup());
    final firstRepo = repo;
    firstRepo.heldTasks = Completer<List<ReadingTask>>();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          key: const Key('home'),
          repository: firstRepo,
          user: const ReaderUser('student', 'Alex', UserRole.student),
        ),
      ),
    );
    for (var i = 0; i < 24; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    final second = UiRepository(
      firstRepo.session,
      ReadingTask(
        'other',
        const ReadingMaterial(
          id: 'other',
          title: 'Other account passage',
          passage: 'Other',
          grade: 7,
          difficulty: 'Introductory',
          questions: [],
        ),
        'other',
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          key: const Key('home'),
          repository: second,
          user: const ReaderUser('other', 'Sam', UserRole.student),
        ),
      ),
    );
    await settle(tester);
    expect(find.text('Other account passage'), findsOneWidget);
    firstRepo.heldTasks!.complete([firstRepo.activity]);
    await settle(tester);
    expect(find.text('Other account passage'), findsOneWidget);
    expect(find.byKey(const Key('task-actions-activity')), findsNothing);
    await cleanup(tester);
  });
  testWidgets(
    'saved audio opens a stale task with its cloud result and locks the quiz',
    (tester) async {
      await tester.runAsync(() => setup());
      repo.grades = [quizResult()];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ReadAloudSavedScreen(repository: repo)),
        ),
      );
      await settle(tester);
      await tap(tester, find.text('Open activity'));
      await tester.scrollUntilVisible(
        find.text('View quiz result'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('View quiz result'), findsOneWidget);
      expect(find.text('Start quiz'), findsNothing);
      await tester.drag(find.byType(ListView).last, const Offset(0, -1200));
      await settle(tester);
      expect(find.text('Review questions'), findsOneWidget);
      await cleanup(tester);
    },
  );
  testWidgets(
    'Saved audio remains accessible on cloud failure and Sync now sends same take',
    (tester) async {
      await tester.runAsync(() => setup());
      await tester.runAsync(() async {
        await runtime.start(repo.activity);
        await runtime.stop(repo.activity);
      });
      api.offline = true;
      await tester.runAsync(() => runtime.submit(repo.activity, api.take.id));
      repo.cloudError = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ReadAloudSavedScreen(repository: repo)),
        ),
      );
      await settle(tester);
      expect(find.text('Audio'), findsOneWidget);
      expect(find.textContaining('kept'), findsWidgets);
      await tap(tester, find.text('Open activity'));
      await tester.drag(find.byType(ListView).last, const Offset(0, -1200));
      await settle(tester);
      expect(find.text('Review questions'), findsOneWidget);
      await tester.pageBack();
      await settle(tester);
      api.offline = false;
      await tap(tester, find.text('Sync now'));
      expect(runtime.snapshot('activity').received, isTrue);
      expect(
        await tester.runAsync(
          () => runtime.work.audioPath('activity', api.take.id),
        ),
        isNotEmpty,
      );
      await cleanup(tester);
    },
  );
  testWidgets('Submissions Sync now also drains immutable pending audio', (
    tester,
  ) async {
    await tester.runAsync(() => setup());
    await tester.runAsync(() async {
      await runtime.start(repo.activity);
      await runtime.stop(repo.activity);
    });
    api.offline = true;
    await tester.runAsync(() => runtime.submit(repo.activity, api.take.id));
    final box = (await tester.runAsync(
      () async => attachOutbox(
        repo,
        const ReaderUser('student', 'Alex', UserRole.student),
      )!,
    ))!;
    await tester.runAsync(() => box.enqueue(repo.activity, [0], 'quiz-once'));
    await tester.pumpWidget(
      MaterialApp(
        home: OutboxScreen(repository: repo, outbox: box),
      ),
    );
    await settle(tester);
    api.offline = false;
    await tap(tester, find.text('Sync now'));
    expect(runtime.snapshot('activity').received, isTrue);
    expect(repo.quizSends, 1);
    await cleanup(tester);
    detachOutbox(repo, box);
  });
  testWidgets('teacher details groups recordings under each assignment', (
    tester,
  ) async {
    await tester.runAsync(() => setup(userId: 'teacher'));
    await tester.pumpWidget(
      MaterialApp(
        home: StudentDetailScreen(
          repository: repo,
          studentId: 'student',
          name: 'Alex',
          classes: const [],
          materials: const [],
        ),
      ),
    );
    await settle(tester);
    expect(find.text('Recordings'), findsOneWidget);
    await tap(tester, find.text('Open recording'));
    expect(find.byType(RecordingReviewScreen), findsOneWidget);
    await cleanup(tester);
  });
  testWidgets(
    'teacher private playback and explicit feedback use teacher identity and clear files on exit',
    (tester) async {
      await tester.runAsync(() => setup(userId: 'teacher'));
      api.take = api.take.copyWith(
        state: 'received',
        receipt: receipt(api.take.id),
      );
      await tester.pumpWidget(review());
      await settle(tester);
      await tap(tester, find.text('Play'));
      expect(player.plays, 1);
      expect(await tester.runAsync(() => File(player.path!).exists()), isTrue);
      await tap(tester, find.text('Pause'));
      expect(player.pauses, 1);
      await tester.enterText(
        find.byKey(const Key('recording-feedback')),
        'Clear and thoughtful reading.',
      );
      expect(api.reviewed, isNull);
      await tap(tester, find.text('Save feedback'));
      expect(api.reviewed, 'Clear and thoughtful reading.');
      expect(api.callers.every((id) => id == 'teacher'), isTrue);
      final path = player.path!;
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
      expect(await tester.runAsync(() => File(path).exists()), isFalse);
      await cleanup(tester);
    },
  );
  testWidgets('unsaved teacher feedback warns before leaving', (tester) async {
    await tester.runAsync(() => setup(userId: 'teacher'));
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => RecordingReviewScreen(
                    repository: repo,
                    task: repo.activity,
                    studentName: 'Alex',
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tap(tester, find.text('Open'));
    await tester.enterText(
      find.byKey(const Key('recording-feedback')),
      'Unsaved',
    );
    await tester.pageBack();
    await settle(tester);
    expect(find.text('Leave without saving?'), findsOneWidget);
    expect(api.reviewed, isNull);
    await tap(tester, find.text('Keep editing'));
    expect(find.text('Unsaved'), findsOneWidget);
    await cleanup(tester);
  });
  testWidgets(
    'retry grant confirms target and reuses persisted UUID after timeout and reopen',
    (tester) async {
      await tester.runAsync(() => setup(userId: 'teacher'));
      api.remaining = 0;
      api.grantTimeout = true;
      await tester.pumpWidget(review());
      await settle(tester);
      await tap(tester, find.text('Allow another take'));
      expect(find.textContaining('Alex'), findsWidgets);
      expect(find.textContaining('Read'), findsWidgets);
      await tap(tester, find.text('Allow one take'));
      expect(api.grants, hasLength(1));
      final first = api.grants.single;
      final persisted = await tester.runAsync(
        () => repo.localWork.read('audio_grant', 'activity'),
      );
      expect(persisted?['requestId'], first);
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
      api.grantTimeout = false;
      await tester.pumpWidget(review());
      await settle(tester);
      await tap(tester, find.text('Retry grant'));
      expect(api.grants, [first, first]);
      expect(find.text('Allow another take'), findsNothing);
      await cleanup(tester);
    },
  );
  testWidgets('assignment and review fit 320px at 200 percent text', (
    tester,
  ) async {
    await tester.runAsync(() => setup(userId: 'teacher'));
    tester.view.physicalSize = const Size(320, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Widget scaled(Widget child) => MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2)),
        child: child,
      ),
    );
    await tester.pumpWidget(
      scaled(
        AssignmentDialog(
          repository: repo,
          material: repo.activity.material,
          classes: const [
            ClassRoom('c', 'Class', 'CODE', ['student']),
          ],
        ),
      ),
    );
    await settle(tester);
    await tap(tester, find.text('Read aloud'));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(
      scaled(
        RecordingReviewScreen(
          repository: repo,
          task: repo.activity,
          studentName: 'Alex',
        ),
      ),
    );
    await settle(tester);
    await tap(tester, find.text('Take history'));
    expect(tester.takeException(), isNull);
    await cleanup(tester);
  });
  testWidgets('leaving review cancels a held private download promptly', (
    tester,
  ) async {
    await tester.runAsync(() => setup(userId: 'teacher'));
    api.take = api.take.copyWith(
      state: 'received',
      receipt: receipt(api.take.id),
    );
    api.pendingDownload = Completer<Uint8List>();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => RecordingReviewScreen(
                    repository: repo,
                    task: repo.activity,
                    studentName: 'Alex',
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tap(tester, find.text('Open'));
    await tester.runAsync(() => tester.tap(find.text('Play')));
    await tester.pump();
    await tester.pageBack();
    await settle(tester);
    expect(find.byType(RecordingReviewScreen), findsNothing);
    api.pendingDownload!.complete(Uint8List.fromList([1, 2, 3]));
    await settle(tester);
    expect(player.plays, 0);
    await cleanup(tester);
  });
  testWidgets(
    'teacher lifecycle clears private playback and keeps feedback draft',
    (tester) async {
      await tester.runAsync(() => setup(userId: 'teacher'));
      api.take = api.take.copyWith(
        state: 'received',
        receipt: receipt(api.take.id),
      );
      await tester.pumpWidget(review());
      await settle(tester);
      await tap(tester, find.text('Play'));
      final path = player.path!;
      await tester.enterText(
        find.byKey(const Key('recording-feedback')),
        'Draft stays',
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await settle(tester);
      expect(await tester.runAsync(() => File(path).exists()), isFalse);
      expect(find.text('Draft stays'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await cleanup(tester);
    },
  );
  testWidgets('Home suspension stops capture and preserves unsent file', (
    tester,
  ) async {
    await tester.runAsync(() => setup());
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          repository: repo,
          user: const ReaderUser('student', 'Alex', UserRole.student),
        ),
      ),
    );
    await settle(tester);
    Future<void>? starting;
    await tester.runAsync(() async {
      starting = runtime.start(repo.activity);
    });
    await settle(tester);
    await tester.runAsync(() => starting!);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await settle(tester);
    expect(runtime.recording, isFalse);
    expect(runtime.snapshot('activity').takes.single.state, 'interrupted');
    expect(
      await tester.runAsync(
        () => runtime.work.hasAudio('activity', api.take.id),
      ),
      isTrue,
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await cleanup(tester);
  });
  testWidgets(
    'expired audio retains history completion and feedback without Play',
    (tester) async {
      await tester.runAsync(() => setup(userId: 'teacher'));
      api.take = api.take.copyWith(
        state: 'received',
        receipt: receipt(api.take.id, expired: true),
      );
      await tester.pumpWidget(review());
      await settle(tester);
      expect(find.textContaining('Audio unavailable'), findsWidgets);
      expect(find.text('Play'), findsNothing);
      expect(runtime.snapshot('activity').received, isTrue);
      await tap(tester, find.text('Take history'));
      expect(find.textContaining('Take 1'), findsWidgets);
      await cleanup(tester);
    },
  );
  testWidgets(
    'legacy receipt plays privately with no invented take count and satisfies completion',
    (tester) async {
      await tester.runAsync(() => setup(userId: 'teacher', mode: null));
      api.legacy = RecordingReceipt(
        id: 'legacy',
        assignmentId: 'activity',
        state: 'accepted',
        bytes: 3,
        durationMs: 1000,
        acceptedAt: DateTime.now(),
        expiresAt: DateTime.now().add(const Duration(days: 10)),
      );
      repo.activity = ReadingTask(
        'activity',
        repo.activity.material,
        'student',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: StudentDetailScreen(
            repository: repo,
            studentId: 'student',
            name: 'Alex',
            classes: const [],
            materials: const [],
          ),
        ),
      );
      await settle(tester);
      expect(find.text('Open recording'), findsOneWidget);
      await tap(tester, find.text('Open recording'));
      expect(find.textContaining('Legacy recording'), findsWidgets);
      expect(find.textContaining('Take 1'), findsNothing);
      await tap(tester, find.text('Play'));
      expect(api.legacyDownloads, 1);
      expect(api.downloads, 0);
      expect(runtime.snapshot('activity').received, isTrue);
      final prior = api.histories;
      Future<void>? syncing;
      await tester.runAsync(() async {
        syncing = runtime.syncNow();
      });
      await settle(tester);
      await tester.runAsync(() => syncing!);
      expect(api.histories, prior);
      await cleanup(tester);
    },
  );
}
