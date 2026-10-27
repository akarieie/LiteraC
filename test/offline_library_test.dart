import 'dart:io';
import 'package:reading_practice/submission_outbox.dart';
import 'dart:ffi';
import 'package:sqlite3/open.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:reading_practice/domain.dart';
import 'package:reading_practice/local_work.dart';
import 'package:reading_practice/offline_library.dart';
import 'package:reading_practice/offline_models.dart';
import 'package:reading_practice/sqlite_work_store.dart';

OfflineDownload download({
  String passage = 'The class saves rainwater.',
  String id = 'assignment',
}) => OfflineDownload(
  task: ReadingTask(
    id,
    ReadingMaterial(
      id: 'material',
      title: 'Rainwater',
      passage: passage,
      grade: 7,
      difficulty: 'Introductory',
      vocabulary: const {'collect': 'Gather together'},
      questions: const [
        ReadingQuestion('What is saved?', [
          'Water',
          'Paper',
          'Soil',
        ], 'Main idea'),
      ],
    ),
    'student',
    classId: 'class',
  ),
  savedAt: DateTime.utc(2026, 10, 26),
);

void main() {
  if (Platform.isLinux) {
    open.overrideFor(
      OperatingSystem.linux,
      () => DynamicLibrary.open('libsqlite3.so.0'),
    );
  }
  sqfliteFfiInit();
  late Directory folder;
  late String path;
  late SqliteWorkStore store;
  final scope = offlineScope('project', 'student');
  setUp(() async {
    folder = await Directory.systemTemp.createTemp('literac-offline-');
    path = '${folder.path}/library.db';
    store = SqliteWorkStore(factory: databaseFactoryFfiNoIsolate, path: path);
  });
  tearDown(() async {
    await store.close();
    await folder.delete(recursive: true);
  });

  test('queued first answers survive restart and download removal', () async {
    final session = store.forAccount(scope);
    final entry = OutboxEntry.create(
      download().task,
      [0],
      'first',
      DateTime.utc(2026),
    );
    await store.write(scope, 'outbox', 'assignment', entry.toMap());
    final other = OutboxEntry.create(
      download().task,
      [1],
      'second',
      DateTime.utc(2026),
    );
    await expectLater(
      store.write(scope, 'outbox', 'assignment', other.toMap()),
      throwsStateError,
    );
    await store.write(
      scope,
      'downloads',
      'assignment',
      encodeDownload(download()),
    );
    await store.remove(scope, 'downloads', 'assignment');
    await store.close();
    store = SqliteWorkStore(factory: databaseFactoryFfiNoIsolate, path: path);
    final restored = OutboxEntry.fromMap(
      (await store.read(scope, 'outbox', 'assignment'))!,
    );
    expect(restored.answers, [0]);
    expect(restored.localId, 'first');
    expect(
      await store.list(offlineScope('project', 'other-student'), 'outbox'),
      isEmpty,
    );
    expect(await session.list('downloads'), isEmpty);
  });

  test(
    'received result persists and a mismatched result cannot replace it',
    () async {
      final t = download().task;
      OfflineDownload received(String studentId) => OfflineDownload(
        task: ReadingTask(
          t.id,
          t.material,
          t.studentId,
          classId: t.classId,
          submitted: true,
        ),
        savedAt: DateTime.utc(2026, 10, 26),
        result: ReadingResult(
          id: 'result',
          assignmentId: t.id,
          studentId: studentId,
          materialId: t.material.id,
          title: t.material.title,
          correct: 1,
          total: 1,
          skills: const {
            'Main idea': [1, 1],
          },
          feedback: const ['Correct: The class saves rainwater.'],
          attemptNumber: 1,
          createdAt: DateTime.utc(2026, 10, 25),
        ),
      );
      await store.write(
        scope,
        'downloads',
        t.id,
        encodeDownload(received('student')),
      );
      await expectLater(
        store.write(
          scope,
          'downloads',
          t.id,
          encodeDownload(received('another-student')),
        ),
        throwsFormatException,
      );
      await store.close();
      store = SqliteWorkStore(factory: databaseFactoryFfiNoIsolate, path: path);
      final d = decodeDownload((await store.read(scope, 'downloads', t.id))!);
      expect(d.task.submitted, isTrue);
      expect(d.result!.correct, 1);
      expect(d.result!.feedback, ['Correct: The class saves rainwater.']);
    },
  );

  test('complete download survives database close and reopening', () async {
    await store.write(
      scope,
      'downloads',
      'assignment',
      encodeDownload(download()),
    );
    await store.close();
    store = SqliteWorkStore(factory: databaseFactoryFfiNoIsolate, path: path);
    final saved = decodeDownload(
      (await store.read(scope, 'downloads', 'assignment'))!,
    );
    expect(saved.task.material.passage, 'The class saves rainwater.');
    expect(saved.task.material.vocabulary, {'collect': 'Gather together'});
    expect(saved.task.material.questions.single.options, [
      'Water',
      'Paper',
      'Soil',
    ]);
    expect(saved.savedAt, DateTime.utc(2026, 10, 26));
    expect(
      await store.list(offlineScope('other-project', 'student'), 'downloads'),
      isEmpty,
    );
    expect(
      await store.list(offlineScope('project', 'other-student'), 'downloads'),
      isEmpty,
    );
  });

  test('incomplete or wrong-owner replacement preserves old bundle', () async {
    final good = encodeDownload(download());
    await store.write(scope, 'downloads', 'assignment', good);
    final broken = encodeDownload(download());
    (broken['material'] as Map).remove('questions');
    await expectLater(
      store.write(scope, 'downloads', 'assignment', broken),
      throwsFormatException,
    );
    await expectLater(
      store.write(
        offlineScope('project', 'someone-else'),
        'downloads',
        'assignment',
        good,
      ),
      throwsFormatException,
    );
    final saved = decodeDownload(
      (await store.read(scope, 'downloads', 'assignment'))!,
    );
    expect(saved.task.material.questions.length, 1);
  });

  test(
    'SQLite insertion failure rolls back and retains prior verified copy',
    () async {
      await store.write(
        scope,
        'downloads',
        'assignment',
        encodeDownload(download()),
      );
      final db = await databaseFactoryFfiNoIsolate.openDatabase(path);
      await db.execute(
        "CREATE TRIGGER reject_download BEFORE INSERT ON offline_records WHEN NEW.payload LIKE '%blocked%' BEGIN SELECT RAISE(ABORT, 'simulated write failure'); END",
      );
      await expectLater(
        store.write(
          scope,
          'downloads',
          'assignment',
          encodeDownload(download(passage: 'blocked')),
        ),
        throwsA(anything),
      );
      final saved = decodeDownload(
        (await store.read(scope, 'downloads', 'assignment'))!,
      );
      expect(saved.task.material.passage, 'The class saves rainwater.');
    },
  );

  test(
    'corruption is visible and removable without hiding healthy entries',
    () async {
      await store.write(
        scope,
        'downloads',
        'assignment',
        encodeDownload(download()),
      );
      final db = await databaseFactoryFfiNoIsolate.openDatabase(path);
      await db.update(
        'offline_records',
        {'payload': '{}'},
        where: 'scope = ? AND kind = ?',
        whereArgs: [scope, 'downloads'],
      );
      final library = DownloadLibrary(
        session: store.forAccount(scope),
        studentId: 'student',
        isActive: () => true,
      );
      await library.save(download(id: 'healthy'));
      final entries = await library.list();
      expect(entries.firstWhere((e) => e.id == 'assignment').download, isNull);
      expect(entries.firstWhere((e) => e.id == 'healthy').download, isNotNull);
      await expectLater(library.open('assignment'), throwsFormatException);
      await library.remove('assignment');
      expect((await library.list()).single.id, 'healthy');
    },
  );

  test(
    'removal preserves answer drafts and closed sessions cannot read',
    () async {
      final drafts = MemoryWorkStore().forAccount(scope);
      await drafts.write('quiz', 'assignment', {
        'answers': [1],
      });
      var active = true;
      final library = DownloadLibrary(
        session: store.forAccount(scope),
        studentId: 'student',
        isActive: () => active,
      );
      await library.save(download());
      await library.remove('assignment');
      expect((await drafts.read('quiz', 'assignment'))!['answers'], [1]);
      await library.save(download());
      active = false;
      await expectLater(library.open('assignment'), throwsStateError);
      await expectLater(library.remove('assignment'), throwsStateError);
    },
  );

  test(
    'refresh rejects changed content and retains the prior download',
    () async {
      final library = DownloadLibrary(
        session: store.forAccount(scope),
        studentId: 'student',
        isActive: () => true,
      );
      await library.save(download());
      await expectLater(
        library.save(download(passage: 'Different version')),
        throwsFormatException,
      );
      expect(
        (await library.open('assignment')).task.material.passage,
        'The class saves rainwater.',
      );
    },
  );

  test(
    'profile fallback accepts network failures only and validates identity',
    () {
      expect(offlineNetworkFailure('unavailable'), isTrue);
      expect(offlineNetworkFailure('deadline-exceeded'), isTrue);
      expect(offlineNetworkFailure('permission-denied'), isFalse);
      expect(offlineNetworkFailure('unauthenticated'), isFalse);
      final data = encodeOfflineProfile(
        const ReaderUser('student', 'Alex', UserRole.student),
        DateTime.utc(2026, 10, 26),
      );
      expect(decodeOfflineProfile(data, 'student').user.name, 'Alex');
      expect(
        () => decodeOfflineProfile(data, 'another-user'),
        throwsFormatException,
      );
    },
  );
}
