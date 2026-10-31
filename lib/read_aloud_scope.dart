import 'audio_capture.dart';
import 'audio_playback.dart';
import 'audio_work.dart';
import 'domain.dart';
import 'offline_models.dart';
import 'read_aloud_api.dart';
import 'read_aloud_runtime.dart';
import 'recording_service.dart';

typedef ReadAloudRuntimeFactory =
    ReadAloudRuntime Function(ReadingRepository repository, ReaderUser user);
final _runtimes = Expando<ReadAloudRuntime>();
final _factories = Expando<ReadAloudRuntimeFactory>();
ReadAloudRuntime? readAloudFor(ReadingRepository repository) =>
    _runtimes[repository];

/// Install before attaching; tests supply ordinary recorder/API/file interfaces.
void configureReadAloud(
  ReadingRepository repository,
  ReadAloudRuntimeFactory factory,
) {
  _factories[repository] = factory;
}

ReadAloudRuntime? attachReadAloud(
  ReadingRepository repository,
  ReaderUser user,
) {
  final previous = _runtimes[repository];
  if (previous != null && previous.userId == user.id && previous.active) {
    return previous;
  }
  previous?.dispose();
  final factory = _factories[repository];
  if (factory != null) {
    final runtime = factory(repository, user);
    _runtimes[repository] = runtime;
    return runtime;
  }
  if (repository.isDemo || repository is! RecordingProvider) return null;
  final service = (repository as RecordingProvider).recordings;
  final session = repository.downloadedWork;
  if (service == null || session == null) return null;
  final scope = session.scope;
  final runtime = ReadAloudRuntime(
    userId: user.id,
    work: AudioWork(scope: scope),
    api: GatewayReadAloudApi(service),
    capture: NativeAudioCapture(),
    playback: NativeAudioPlayback(),
    isActive: () => (repository.downloadedWork)?.scope == scope,
    offlinePracticeAllowed: (task) =>
        offlinePracticeAvailable(repository, user, scope, task),
  );
  _runtimes[repository] = runtime;
  return runtime;
}

/// [user] is the verified session identity supplied when Home attaches the
/// runtime. offlineProfileVerifiedAt only controls the cached-login notice.
Future<bool> offlinePracticeAvailable(
  ReadingRepository repository,
  ReaderUser user,
  String scope,
  ReadingTask task,
) async {
  if (user.role != UserRole.student ||
      task.studentId != user.id ||
      task.readAloudMode != 'practice' ||
      repository.downloadedWork?.scope != scope) {
    return false;
  }
  try {
    final saved = await repository.downloadedWork?.read('downloads', task.id);
    if (saved == null || repository.downloadedWork?.scope != scope) {
      return false;
    }
    final d = decodeDownload(saved);
    return d.task.id == task.id &&
        d.task.studentId == user.id &&
        d.task.readAloudMode == 'practice' &&
        downloadSignature(d) ==
            downloadSignature(OfflineDownload(task: task, savedAt: d.savedAt));
  } catch (_) {
    return false;
  }
}

Future<void> detachReadAloud(
  ReadingRepository repository,
  ReadAloudRuntime? runtime,
) async {
  if (identical(_runtimes[repository], runtime)) _runtimes[repository] = null;
  try {
    await runtime?.deactivate();
  } finally {
    runtime?.dispose();
  }
}
