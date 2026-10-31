import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/demo_repository.dart';
import 'package:reading_practice/domain.dart';
import 'package:reading_practice/local_work.dart';
import 'package:reading_practice/offline_models.dart';
import 'package:reading_practice/read_aloud_scope.dart';
import 'read_aloud_runtime_test.dart' show taskWithMode;

class SessionRepository extends DemoRepository {
  SessionRepository(this.session, this.cachedAt);
  WorkSession? session;
  DateTime? cachedAt;
  @override
  bool get isDemo => false;
  @override
  WorkSession? get downloadedWork => session;
  @override
  DateTime? get offlineProfileVerifiedAt => cachedAt;
}

void main() {
  const user = ReaderUser('student', 'Alex', UserRole.student);
  for (final cached in [false, true]) {
    test(
      '${cached ? 'cached offline' : 'online verified then offline'} session permits matching complete practice download',
      () async {
        final session = MemoryWorkStore().forAccount(
          offlineScope('project', user.id),
        );
        final repo = SessionRepository(
          session,
          cached ? DateTime.utc(2026) : null,
        );
        final task = taskWithMode('practice');
        await session.write(
          'downloads',
          task.id,
          encodeDownload(
            OfflineDownload(task: task, savedAt: DateTime.utc(2026)),
          ),
        );
        expect(
          await offlinePracticeAvailable(repo, user, session.scope, task),
          true,
        );
        repo.session = MemoryWorkStore().forAccount(
          offlineScope('project', 'other'),
        );
        expect(
          await offlinePracticeAvailable(repo, user, session.scope, task),
          false,
        );
      },
    );
  }
  test(
    'offline predicate refuses missing or mismatched complete downloads',
    () async {
      final session = MemoryWorkStore().forAccount(
        offlineScope('project', user.id),
      );
      final repo = SessionRepository(session, null);
      final task = taskWithMode('practice');
      expect(
        await offlinePracticeAvailable(repo, user, session.scope, task),
        false,
      );
      await session.write(
        'downloads',
        task.id,
        encodeDownload(
          OfflineDownload(
            task: taskWithMode('assessed'),
            savedAt: DateTime.utc(2026),
          ),
        ),
      );
      expect(
        await offlinePracticeAvailable(repo, user, session.scope, task),
        false,
      );
      await session.write('downloads', task.id, {'incomplete': true});
      expect(
        await offlinePracticeAvailable(repo, user, session.scope, task),
        false,
      );
    },
  );
}
