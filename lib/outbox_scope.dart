import 'domain.dart';
import 'submission_outbox.dart';
import 'submission_transport.dart';
import 'offline_library.dart';

// Repository identity owns a single coordinator. Routed screens reuse it;
// the student workspace owns foreground lifecycle and disposal.
final _boxes = Expando<SubmissionOutbox>();
SubmissionOutbox? outboxFor(ReadingRepository repository) => _boxes[repository];
SubmissionOutbox? attachOutbox(ReadingRepository repository, ReaderUser user) {
  final session = repository.downloadedWork;
  if (session == null || user.role != UserRole.student) return null;
  _boxes[repository]?.dispose();
  final box = SubmissionOutbox(
    session: session,
    isActive: () => repository.downloadedWork?.scope == session.scope,
    send: (entry) async {
      if (repository is QueuedSubmissionSender) {
        return (repository as QueuedSubmissionSender).sendQueued(entry);
      }
      try {
        return SendReceipt(
          result: await repository.submit(
            entry.bundle.task,
            entry.answers,
            entry.localId,
          ),
        );
      } on SubmissionPending {
        return const SendReceipt();
      }
    },
    onReceipt: (entry, receipt) async {
      if (repository.downloadedWork?.scope != session.scope) return;
      // Cleanup never precedes the coordinator's durable receipt write.
      await repository.localWork?.remove('quiz', entry.id);
      if (repository.downloadedWork?.scope != session.scope) return;
      final library = DownloadLibrary(
        session: session,
        studentId: user.id,
        isActive: () => repository.downloadedWork?.scope == session.scope,
      );
      if (await session.read('downloads', entry.id) != null) {
        await library.recordReceipt(entry.id, receipt.result);
      }
    },
  );
  _boxes[repository] = box;
  return box;
}

void detachOutbox(ReadingRepository repository, SubmissionOutbox? box) {
  if (identical(_boxes[repository], box)) _boxes[repository] = null;
  box?.dispose();
}
