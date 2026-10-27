import 'domain.dart';
import 'offline_models.dart';
import 'submission_outbox.dart';

abstract interface class QueuedSubmissionSender {
  Future<SendReceipt> sendQueued(OutboxEntry entry);
}

void verifyQueuedActivity(OutboxEntry entry, ReadingTask online) {
  final local = entry.bundle;
  if (online.id != local.task.id || online.studentId != local.task.studentId) {
    throw const SendFailure('permission-denied');
  }
  if (online.classId != local.task.classId ||
      downloadSignature(
            OfflineDownload(task: online, savedAt: local.savedAt),
          ) !=
          downloadSignature(local)) {
    throw const SendFailure('changed');
  }
}

void verifyAcceptedAnswers(List<int> local, Object? remote) {
  if (remote is! List || remote.length != local.length) {
    throw const SendFailure('conflict');
  }
  for (var i = 0; i < local.length; i++) {
    if (remote[i] != local[i]) throw const SendFailure('conflict');
  }
}
