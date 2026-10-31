import 'package:flutter/material.dart';
import 'domain.dart';
import 'outbox_scope.dart';
import 'offline_library.dart';
import 'read_aloud_panel.dart';
import 'read_aloud_scope.dart';
import 'screens.dart';

class ReadAloudSavedScreen extends StatelessWidget {
  const ReadAloudSavedScreen({super.key, required this.repository});
  final ReadingRepository repository;
  @override
  Widget build(BuildContext context) {
    final runtime = readAloudFor(repository);
    if (runtime == null) {
      return const Center(
        child: Text('Real recording is unavailable in this session.'),
      );
    }
    return AnimatedBuilder(
      animation: runtime,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('Audio', style: Theme.of(context).textTheme.titleLarge),
          const Text(
            'Unsent audio stays on this device until a matching receipt is saved. Keep the app open to sync.',
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: runtime.syncing
                  ? null
                  : () async {
                      await Future.wait([
                        runtime.syncNow(),
                        if (outboxFor(repository) case final box?)
                          box.sync(manual: true),
                      ]);
                    },
              icon: const Icon(Icons.sync),
              label: Text(runtime.syncing ? 'Sending…' : 'Sync now'),
            ),
          ),
          if (runtime.storageError != null) Text(runtime.storageError!),
          if (runtime.snapshots
              .where((s) => s.task?.readAloudMode != null)
              .isEmpty)
            const Text('No saved audio yet.'),
          for (final s in runtime.snapshots.where(
            (s) =>
                s.task?.readAloudMode != null &&
                s.task?.studentId == runtime.userId,
          ))
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      s.task!.material.title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(audioCompletion(s)),
                    if (s.errorCode != null) Text(s.errorMessage),
                    for (final t in s.takes) ...[
                      Text(
                        'Take ${t.take.ordinal} · ${t.received
                            ? 'Received'
                            : t.saved
                            ? t.submitted
                                  ? 'Waiting to send · Saved audio kept'
                                  : 'Saved · Not submitted'
                            : t.state}${t.unverified ? ' · Offline practice · Unverified' : ''}',
                      ),
                      if (t.errorCode != null)
                        Text('Sending not confirmed. Saved audio was kept.'),
                      if (t.received && t.saved)
                        TextButton(
                          onPressed: () async {
                            if (await confirmAudioAction(
                              context,
                              'Remove received copy?',
                              'Only this device copy will be removed. Your receipt and take history stay available.',
                              'Remove copy',
                            )) {
                              try {
                                await runtime.removeReceivedCopy(
                                  s.assignmentId,
                                  t.id,
                                );
                              } catch (_) {
                                if (context.mounted) {
                                  message(
                                    context,
                                    'Copy removal not confirmed. Your audio was kept.',
                                  );
                                }
                              }
                            }
                          },
                          child: const Text('Remove received copy'),
                        ),
                    ],
                    TextButton(
                      onPressed: () async {
                        ReadingResult? result;
                        final session = repository.downloadedWork;
                        if (session != null) {
                          try {
                            result = (await DownloadLibrary(
                              session: session,
                              studentId: runtime.userId,
                              isActive: () =>
                                  repository.downloadedWork?.scope ==
                                      session.scope &&
                                  runtime.active,
                            ).open(s.assignmentId)).result;
                          } catch (_) {
                            // A missing or unreadable download must not hide audio.
                          }
                        }
                        try {
                          final results = await repository.results().timeout(
                            const Duration(seconds: 5),
                          );
                          result =
                              results
                                  .where(
                                    (r) =>
                                        r.assignmentId == s.assignmentId &&
                                        r.studentId == runtime.userId,
                                  )
                                  .firstOrNull ??
                              result;
                        } catch (_) {
                          // Keep the cached result and allow offline audio access.
                        }
                        if (!context.mounted || !runtime.active) return;
                        await Navigator.push<void>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ReadingScreen(
                              task: s.task!,
                              repository: repository,
                              allowQuiz: false,
                              quizResult: result,
                            ),
                          ),
                        );
                      },
                      child: const Text('Open activity'),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
