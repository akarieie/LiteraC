import 'package:flutter/material.dart';
import 'domain.dart';
import 'read_aloud_runtime.dart';
import 'recording_service.dart';
import 'downloads_screen.dart';
import 'practice.dart';

String audioTime(Duration value) =>
    '${value.inMinutes}:${(value.inSeconds % 60).toString().padLeft(2, '0')}';

String audioCompletion(ReadAloudSnapshot snapshot) => snapshot.received
    ? 'Recording received'
    : snapshot.retakePending
    ? 'Retake pending'
    : 'Recording pending';

bool audioPlayable(RecordingReceipt? receipt) =>
    receipt?.acceptedAt != null &&
    receipt?.state == 'accepted' &&
    (receipt?.expiresAt == null || receipt!.expiresAt!.isAfter(DateTime.now()));

String audioReceiptLabel(RecordingReceipt receipt) {
  if (!audioPlayable(receipt)) return 'Audio unavailable · Receipt retained';
  final expiry = receipt.expiresAt;
  return '${audioTime(Duration(milliseconds: receipt.durationMs))}${expiry == null ? '' : ' · Expires ${calendarDate(expiry)}'}${receipt.expiringSoon ? ' · Within 7 days' : ''}';
}

String? audioUsageNotice(RecordingReceipt? receipt) {
  if (receipt == null) return null;
  final levels = [receipt.storageUsage, receipt.egressUsage];
  if (levels.contains('blocked')) {
    return 'Recording quota at 90%. Uploads or playback may be unavailable. Unsent audio is kept.';
  }
  if (levels.contains('urgent')) {
    return 'Recording quota at 85%. Ask your teacher about availability.';
  }
  if (levels.contains('warning')) return 'Recording quota at 70%.';
  return null;
}

List<ReadAloudTake> audioHistory(ReadAloudSnapshot snapshot) {
  final takes = {
    for (final t in snapshot.history?.takes ?? <ReadAloudTake>[]) t.id: t,
  };
  for (final local in snapshot.takes) {
    // Server review/receipt remains authoritative; local transitions can be newer.
    final remote = takes[local.id];
    takes[local.id] = ReadAloudTake(
      id: local.id,
      ordinal: local.take.ordinal,
      origin: local.origin,
      state: local.received ? 'received' : local.state,
      superseded: remote?.superseded ?? local.take.superseded,
      sequence: local.take.sequence,
      startedAt: remote?.startedAt ?? local.take.startedAt,
      deviceStartedAt: local.take.deviceStartedAt,
      feedback: remote?.feedback ?? local.take.feedback,
      reviewedAt: remote?.reviewedAt ?? local.take.reviewedAt,
      receipt: remote?.receipt ?? local.receipt,
      events: local.take.events.length > (remote?.events.length ?? 0)
          ? local.take.events
          : remote?.events ?? local.take.events,
    );
  }
  return takes.values.toList()..sort((a, b) => a.ordinal.compareTo(b.ordinal));
}

Future<bool> confirmAudioAction(
  BuildContext context,
  String title,
  String detail,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(detail),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

class AudioTakeHistory extends StatelessWidget {
  const AudioTakeHistory({super.key, required this.snapshot});
  final ReadAloudSnapshot snapshot;
  @override
  Widget build(BuildContext context) => ExpansionTile(
    tilePadding: EdgeInsets.zero,
    title: const Text('Take history'),
    children: [
      const Text(
        'Session history does not verify independent reading. Device times and transitions are reported by the device.',
      ),
      if (audioHistory(snapshot).isEmpty)
        const Text('No take history recorded.'),
      for (final t in audioHistory(snapshot))
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            'Take ${t.ordinal} · ${t.unverified ? 'Offline practice · Unverified' : 'Online authorization'}',
          ),
          subtitle: Text(
            [
              '${t.state[0].toUpperCase()}${t.state.substring(1)}${t.superseded ? ' · Superseded' : ''}',
              if (t.startedAt != null)
                'Server authorization: ${savedTime(t.startedAt!)}',
              if (t.deviceStartedAt != null)
                'Device start: ${savedTime(t.deviceStartedAt!)}',
              if (t.receipt != null) audioReceiptLabel(t.receipt!),
              if (t.receipt == null) 'No received audio',
              for (final e in t.events)
                '${e.sequence}. ${e.state} · Device ${e.deviceAt == null ? 'time unavailable' : savedTime(e.deviceAt!)}${e.observedAt == null ? '' : ' · Observed ${savedTime(e.observedAt!)}'}',
              if (t.reviewedAt != null) 'Reviewed',
              if (t.feedback?.isNotEmpty ?? false)
                'Teacher feedback: ${t.feedback}',
            ].join('\n'),
          ),
        ),
      if (snapshot.history?.legacyReceipt != null)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Legacy recording · Take count unavailable'),
          subtitle: Text(audioReceiptLabel(snapshot.history!.legacyReceipt!)),
        ),
    ],
  );
}

class ReadAloudPanel extends StatefulWidget {
  const ReadAloudPanel({
    super.key,
    required this.task,
    required this.runtime,
    this.demo = false,
  });
  final ReadingTask task;
  final ReadAloudRuntime? runtime;
  final bool demo;
  @override
  State<ReadAloudPanel> createState() => _ReadAloudPanelState();
}

class _ReadAloudPanelState extends State<ReadAloudPanel> {
  String? _error;
  bool _acting = false;
  Future<void> _act(Future<void> Function() action) async {
    if (_acting) return;
    setState(() {
      _acting = true;
      _error = null;
    });
    try {
      await action();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Action not confirmed. Your saved audio was kept. Try Sync now.',
        );
      }
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final runtime = widget.runtime;
    if (runtime == null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            widget.demo
                ? 'Real recording is unavailable in the demo.'
                : 'Real recording is unavailable in this session. Ask an administrator to enable it.',
          ),
        ),
      );
    }
    return AnimatedBuilder(
      animation: runtime,
      builder: (context, _) {
        final s = runtime.snapshot(widget.task.id);
        final selected = s.takes
            .where((t) => t.id == s.selectedTakeId)
            .firstOrNull;
        final candidate =
            (widget.task.readAloudMode == 'assessed' ||
                    s.acceptedPracticeFinalId != null
                ? s.takes.where((t) => t.id == s.requiredTakeId).firstOrNull
                : null) ??
            (s.acceptedPracticeFinalId == null
                ? selected ??
                      s.takes
                          .where((t) => t.saved && t.state != 'discarded')
                          .lastOrNull
                : null);
        final finalExists =
            s.history?.currentFinalTakeId != null ||
            s.received ||
            s.takes.any((t) => t.submitted);
        final remaining =
            s.history?.remainingStarts ??
            (widget.task.readAloudMode == 'practice'
                ? 3 - s.takes.length
                : null);
        final canStart =
            !s.busy &&
            !_acting &&
            (remaining == null || remaining > 0) &&
            !(widget.task.readAloudMode == 'practice' && finalExists);
        final readySubmit =
            candidate != null &&
            candidate.saved &&
            !candidate.submitted &&
            !candidate.received &&
            candidate.state != 'discarded';
        final takes = audioHistory(s);
        final feedback = takes
            .where((t) => t.feedback != null || t.reviewedAt != null)
            .toList();
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Read aloud · ${widget.task.readAloudMode == 'practice' ? 'Practice' : 'Assessed'}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  s.recording
                      ? 'Recording · ${audioTime(s.elapsed)} / 2:59'
                      : s.received
                      ? 'Recording received'
                      : candidate?.saved == true
                      ? '${candidate?.state == 'interrupted' ? 'Interrupted · ' : ''}Saved on this device${s.pending ? ' · Waiting to send' : ' · Not submitted'}'
                      : 'Save a recording before your first quiz.',
                ),
                if (remaining != null)
                  Text(
                    '$remaining ${remaining == 1 ? 'take' : 'takes'} remaining',
                  ),
                const SizedBox(height: 8),
                const Text(
                  'Your assigned teacher can listen. Received audio expires after 30 days.',
                ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: s.recording
                      ? () => _act(() => runtime.stop(widget.task))
                      : readySubmit
                      ? (_acting || s.busy
                            ? null
                            : () => _act(
                                () => runtime.submit(widget.task, candidate.id),
                              ))
                      : canStart
                      ? () => _act(() => runtime.start(widget.task))
                      : null,
                  child: Text(
                    s.recording
                        ? 'Stop'
                        : readySubmit
                        ? 'Submit recording'
                        : 'Start recording',
                  ),
                ),
                if (candidate?.state == 'failed' &&
                    candidate?.saved != true &&
                    !s.recording)
                  const Text(
                    'No usable recording was saved for this take. Its history was kept.',
                  ),
                if (remaining == 0 && !s.recording)
                  Text(
                    widget.task.readAloudMode == 'assessed'
                        ? 'Ask your teacher if you need another take.'
                        : 'No practice takes remain.',
                  ),
                if (s.practiceConflict)
                  const Text(
                    'Another practice recording was received. Your local recording was kept.',
                  ),
                if (s.errorCode != null) Text(s.errorMessage),
                if (runtime.storageError != null) Text(runtime.storageError!),
                if (runtime.playbackError != null) Text(runtime.playbackError!),
                if (_error != null) Text(_error!),
                for (final t in feedback)
                  Text(
                    'Take ${t.ordinal} · ${t.reviewedAt == null ? 'Unreviewed' : 'Reviewed'}${t.feedback?.isNotEmpty == true ? '\n${t.feedback}' : ''}',
                  ),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('Recording details'),
                  children: [
                    const Text('No recording runs in the background.'),
                    if (!s.recording)
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          if (candidate?.saved == true)
                            TextButton(
                              onPressed: _acting
                                  ? null
                                  : () => _act(
                                      () => runtime.playLocal(
                                        widget.task.id,
                                        candidate!.id,
                                      ),
                                    ),
                              child: const Text('Listen'),
                            ),
                          if (candidate?.saved != true &&
                              s.received &&
                              audioPlayable(
                                takes
                                    .where((t) => t.id == s.requiredTakeId)
                                    .firstOrNull
                                    ?.receipt,
                              ))
                            TextButton(
                              onPressed: _acting
                                  ? null
                                  : () => _act(
                                      () => runtime.playReceived(
                                        widget.task.id,
                                        s.requiredTakeId!,
                                      ),
                                    ),
                              child: const Text('Listen'),
                            ),
                          TextButton(
                            onPressed: () => _act(runtime.playback.pause),
                            child: const Text('Pause'),
                          ),
                          if (widget.task.readAloudMode == 'practice' &&
                              !finalExists &&
                              candidate != null &&
                              !candidate.submitted) ...[
                            TextButton(
                              onPressed: canStart
                                  ? () async {
                                      if (await confirmAudioAction(
                                            context,
                                            'Record another take?',
                                            'Your previous take and history stay on this device. Choose a final take before submitting.',
                                            'Start another',
                                          ) &&
                                          mounted) {
                                        await _act(
                                          () => runtime.start(widget.task),
                                        );
                                      }
                                    }
                                  : null,
                              child: const Text('Record another'),
                            ),
                            TextButton(
                              onPressed: _acting
                                  ? null
                                  : () async {
                                      if (await confirmAudioAction(
                                            context,
                                            'Discard this take?',
                                            'This take will no longer be selected. Its saved bytes and history are kept.',
                                            'Discard take',
                                          ) &&
                                          mounted) {
                                        await _act(
                                          () => runtime.discard(
                                            widget.task,
                                            candidate.id,
                                          ),
                                        );
                                      }
                                    },
                              child: const Text('Discard'),
                            ),
                          ],
                        ],
                      ),
                    if (widget.task.readAloudMode == 'practice' && !finalExists)
                      for (final t in s.takes.where(
                        (t) => t.saved && t.state != 'discarded',
                      ))
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            'Take ${t.take.ordinal}${t.id == s.selectedTakeId ? ' · Selected' : ''}${t.unverified ? ' · Unverified' : ''}',
                          ),
                          trailing: t.id == s.selectedTakeId
                              ? null
                              : TextButton(
                                  onPressed: s.recording || _acting
                                      ? null
                                      : () async {
                                          if (await confirmAudioAction(
                                                context,
                                                'Select this take?',
                                                'Replace the selected candidate with take ${t.take.ordinal}? All take history is kept.',
                                                'Select',
                                              ) &&
                                              mounted) {
                                            await _act(
                                              () => runtime.select(
                                                widget.task,
                                                t.id,
                                              ),
                                            );
                                          }
                                        },
                                  child: const Text('Select'),
                                ),
                        ),
                    AudioTakeHistory(snapshot: s),
                    for (final t in takes)
                      if (audioUsageNotice(t.receipt) != null)
                        Text(audioUsageNotice(t.receipt)!),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
