import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/domain.dart';
import 'package:reading_practice/auth.dart';
import 'package:reading_practice/local_work.dart';
import 'package:reading_practice/offline_library.dart';
import 'package:reading_practice/submission_outbox.dart';
import 'package:reading_practice/offline_models.dart';
import 'package:reading_practice/demo_repository.dart';

void main() {
  const material = ReadingMaterial(
    id: 'm',
    title: 'Passage',
    passage: 'Read this.',
    grade: 7,
    difficulty: 'Introductory',
    questions: [
      ReadingQuestion('What?', ['A', 'B', 'C'], 'Main idea'),
    ],
  );
  OfflineDownload bundle(String? mode) => OfflineDownload(
    task: ReadingTask('a', material, 's', readAloudMode: mode),
    savedAt: DateTime.utc(2026),
  );
  test('mode round trips without changing old material signatures', () {
    final legacy = encodeDownload(bundle(null));
    for (final mode in ['practice', 'assessed']) {
      final encoded = encodeDownload(bundle(mode));
      expect(decodeDownload(encoded).task.readAloudMode, mode);
      expect(encoded['signature'], legacy['signature']);
    }
    legacy.remove('readAloudMode');
    expect(decodeDownload(legacy).task.readAloudMode, isNull);
    expect(
      () => decodeDownload({...legacy, 'readAloudMode': 'invalid'}),
      throwsFormatException,
    );
  });
  test('demo assign rejects invalid mode', () async {
    final repo = DemoRepository();
    await repo.signIn(DemoAccounts.teacherEmail, DemoAccounts.password);
    await expectLater(
      repo.assign('m', 'c', readAloudMode: 'bad'),
      throwsArgumentError,
    );
  });
  test('download receipt and quiz outbox restoration retain mode', () async {
    final work = MemoryWorkStore().forAccount('scope');
    final library = DownloadLibrary(
      session: work,
      studentId: 's',
      isActive: () => true,
    );
    await library.save(bundle('assessed'));
    await library.recordReceipt('a', null);
    expect((await library.open('a')).task.readAloudMode, 'assessed');
    final entry = OutboxEntry.create(
      bundle('practice').task,
      [0],
      'submission',
      DateTime.utc(2026),
    );
    final updated = entry.update(
      receipt: const SendReceipt(),
      status: 'accepted',
      receivedAt: DateTime.utc(2026),
    );
    expect(
      OutboxEntry.fromMap(updated.toMap()).bundle.task.readAloudMode,
      'practice',
    );
  });
  test(
    'teacher selected demo mode survives a fresh student download',
    () async {
      final repo = DemoRepository();
      await repo.signIn(DemoAccounts.teacherEmail, DemoAccounts.password);
      await repo.publish(
        title: 'New passage',
        passage: 'Read this.',
        grade: 7,
        difficulty: 'Introductory',
        questions: material.questions,
        keys: [0],
        explanations: ['Yes.'],
      );
      final m = (await repo.materials()).last;
      await repo.assign(m.id, 'class-demo', readAloudMode: 'assessed');
      final task = (await repo.tasks())
          .where((t) => t.material.id == m.id)
          .single;
      expect(task.readAloudMode, 'assessed');
      await repo.signIn(DemoAccounts.studentEmail, DemoAccounts.password);
      expect(
        (await repo.fetchDownload(task.id)).task.readAloudMode,
        'assessed',
      );
    },
  );
}
