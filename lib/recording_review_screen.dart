import 'dart:async';
import 'package:flutter/material.dart';
import 'audio_work.dart';
import 'domain.dart';
import 'local_work.dart';
import 'read_aloud_panel.dart';
import 'read_aloud_runtime.dart';
import 'read_aloud_scope.dart';
import 'recording_service.dart';

class RecordingReviewScreen extends StatefulWidget {
  const RecordingReviewScreen({
    super.key,
    required this.repository,
    required this.task,
    required this.studentName,
  });
  final ReadingRepository repository;
  final ReadingTask task;
  final String studentName;
  @override
  State<RecordingReviewScreen> createState() => _RecordingReviewScreenState();
}

class _RecordingReviewScreenState extends State<RecordingReviewScreen>
    with WidgetsBindingObserver {
  late final ReadAloudRuntime? _runtime = readAloudFor(widget.repository);
  late final WorkSession? _work = widget.repository.localWork;
  final _feedback = TextEditingController();
  String _savedFeedback = '';
  String? _takeId, _error;
  Map<String, dynamic>? _grant;
  bool _loading = true,
      _busy = false,
      _allowExit = false,
      _leaving = false,
      _grantReadable = true;
  bool get _dirty => _feedback.text != _savedFeedback;
  bool get _active => mounted && !_leaving && (_runtime?.active ?? false);
  // Serialize durable identity allocation across overlapping routes for one account.
  static final _grantTails = <String, Future<void>>{};
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _runtime?.addListener(_changed);
    _feedback.addListener(_changed);
    _load();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _readGrant() async {
    try {
      final data = await _work?.read('audio_grant', widget.task.id);
      if (data != null &&
          (data['requestId'] is! String ||
              !RegExp(
                r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
              ).hasMatch(data['requestId'] as String) ||
              !['pending', 'confirmed'].contains(data['state']) ||
              data['afterOrdinal'] is! int)) {
        throw const FormatException();
      }
      _grant = data;
    } catch (_) {
      _grantReadable = false;
      _error =
          'Could not read saved retry permission. It was preserved. Reopen before granting another take.';
    }
  }

  Future<void> _load() async {
    await _readGrant();
    await _runtime?.load(widget.task);
    if (!mounted) return;
    final s = _runtime?.snapshot(widget.task.id);
    final takes = s == null ? <ReadAloudTake>[] : audioHistory(s);
    _takeId =
        s?.requiredTakeId ??
        s?.history?.currentFinalTakeId ??
        takes.lastOrNull?.id;
    final take = takes.where((t) => t.id == _takeId).firstOrNull;
    _savedFeedback = take?.feedback ?? '';
    _feedback.text = _savedFeedback;
    setState(() => _loading = false);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      unawaited(_runtime?.clearPlayback() ?? Future<void>.value());
    }
  }

  @override
  void dispose() {
    _leaving = true;
    WidgetsBinding.instance.removeObserver(this);
    _runtime?.removeListener(_changed);
    _feedback.dispose();
    unawaited(_runtime?.clearPlayback() ?? Future<void>.value());
    super.dispose();
  }

  Future<bool> _discardEdits() async {
    if (!_dirty) return true;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Leave without saving?'),
            content: const Text('Your feedback edits have not been saved.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Keep editing'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Leave'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _leave() async {
    if (_leaving || !await _discardEdits() || !mounted) return;
    _leaving = true;
    await _runtime?.clearPlayback();
    if (!mounted) return;
    setState(() => _allowExit = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.pop(context);
  }

  Future<void> _action(Future<void> Function() action) async {
    if (_busy || !_active) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (_active) {
        setState(
          () => _error = e is RecordingFailure && e.code == 'timeout'
              ? 'Not confirmed. Keep your feedback or retry the same grant.'
              : e is RecordingFailure &&
                    ['egress-limit', 'storage-limit'].contains(e.code)
              ? 'Recording service quota reached. History and feedback were kept.'
              : 'Action not confirmed. History and feedback were kept. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() => _action(() async {
    final runtime = _runtime!;
    final id = _takeId;
    if (id == null) return;
    final text = _feedback.text;
    await runtime.api.review(
      userId: runtime.userId,
      assignmentId: widget.task.id,
      takeId: id,
      feedback: text,
    );
    if (!_active) return;
    // The response confirms this exact draft; later edits remain dirty.
    _savedFeedback = text;
    await runtime.load(widget.task);
  });
  Future<void> _grantRetry({required bool retry}) async {
    if (_busy || !_grantReadable || _work == null) return;
    if (!retry &&
        !await confirmAudioAction(
          context,
          'Allow another take?',
          'Allow ${widget.studentName} one additional assessed take for “${widget.task.material.title}”? Existing audio and feedback stay available.',
          'Allow one take',
        )) {
      return;
    }
    if (!_active) return;
    await _action(() async {
      final key = '${_work.scope}/${widget.task.id}';
      final previous = _grantTails[key] ?? Future<void>.value();
      final job = previous.catchError((Object _) {}).then((_) async {
        if (!_active) return;
        await _readGrant();
        if (!_grantReadable || !_active) return;
        final runtime = _runtime!;
        final s = runtime.snapshot(widget.task.id);
        final highest = audioHistory(
          s,
        ).fold<int>(0, (n, t) => t.ordinal > n ? t.ordinal : n);
        final pending = _grant?['state'] == 'pending';
        if (!pending) {
          // Permission alone is never a reason to issue another UUID.
          if ((s.history?.remainingStarts ?? 1) > 0 ||
              (_grant != null && highest <= (_grant!['afterOrdinal'] as int))) {
            return;
          }
          _grant = {
            'requestId': audioUuid(),
            'state': 'pending',
            'afterOrdinal': highest,
          };
          await _work.write('audio_grant', widget.task.id, _grant!);
        }
        if (!_active) return;
        await runtime.api.grantRetry(
          userId: runtime.userId,
          assignmentId: widget.task.id,
          requestId: _grant!['requestId'] as String,
        );
        if (!_active) return;
        final confirmed = {..._grant!, 'state': 'confirmed'};
        await _work.write('audio_grant', widget.task.id, confirmed);
        if (!_active) return;
        _grant = confirmed;
        await runtime.load(widget.task);
      });
      _grantTails[key] = job;
      try {
        await job;
      } finally {
        if (identical(_grantTails[key], job)) _grantTails.remove(key);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final runtime = _runtime;
    final s = runtime?.snapshot(widget.task.id);
    final takes = s == null ? <ReadAloudTake>[] : audioHistory(s);
    final take = takes.where((t) => t.id == _takeId).firstOrNull;
    final legacy = s?.history?.legacyReceipt;
    final currentReceipt = take?.receipt ?? (takes.isEmpty ? legacy : null);
    final highest = takes.fold<int>(0, (n, t) => t.ordinal > n ? t.ordinal : n);
    final pendingGrant = _grant?['state'] == 'pending';
    final canGrant =
        widget.task.readAloudMode == 'assessed' &&
        _grantReadable &&
        _work != null &&
        (pendingGrant ||
            ((s?.history?.remainingStarts ?? 1) == 0 &&
                (_grant == null ||
                    highest > (_grant!['afterOrdinal'] as int))));
    return PopScope(
      canPop: _allowExit,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) unawaited(_leave());
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Recording review')),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    widget.studentName,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  Text(
                    widget.task.material.title,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 12),
                  if (runtime == null)
                    const Text('Real recording is unavailable in this session.')
                  else ...[
                    Text(audioCompletion(s!)),
                    if (takes.isEmpty && legacy != null)
                      const Text('Legacy recording · Take count unavailable'),
                    if (takes.isNotEmpty)
                      DropdownButtonFormField<String>(
                        key: ValueKey(_takeId),
                        initialValue: _takeId,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Take'),
                        items: takes
                            .map(
                              (t) => DropdownMenuItem(
                                value: t.id,
                                child: Text(
                                  'Take ${t.ordinal} · ${t.reviewedAt == null ? 'Unreviewed' : 'Reviewed'}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: _busy
                            ? null
                            : (id) async {
                                if (!await _discardEdits() || !_active) return;
                                await runtime.clearPlayback();
                                if (!_active) return;
                                final next = takes.firstWhere(
                                  (t) => t.id == id,
                                );
                                setState(() {
                                  _takeId = id;
                                  _savedFeedback = next.feedback ?? '';
                                  _feedback.text = _savedFeedback;
                                });
                              },
                      ),
                    if (currentReceipt != null)
                      Text(audioReceiptLabel(currentReceipt)),
                    if (currentReceipt == null)
                      const Text('No received audio for this take.'),
                    if (audioUsageNotice(currentReceipt) != null)
                      Text(audioUsageNotice(currentReceipt)!),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        if (audioPlayable(currentReceipt))
                          FilledButton(
                            onPressed: _busy
                                ? null
                                : () => _action(
                                    () => take == null
                                        ? runtime.playLegacyReceived(
                                            widget.task.id,
                                          )
                                        : runtime.playReceived(
                                            widget.task.id,
                                            take.id,
                                          ),
                                  ),
                            child: const Text('Play'),
                          ),
                        if (audioPlayable(currentReceipt))
                          OutlinedButton(
                            onPressed: _busy
                                ? null
                                : () => _action(runtime.playback.pause),
                            child: const Text('Pause'),
                          ),
                      ],
                    ),
                    if (runtime.playbackError != null)
                      Text(runtime.playbackError!),
                    const SizedBox(height: 16),
                    if (take != null) ...[
                      TextField(
                        key: const Key('recording-feedback'),
                        controller: _feedback,
                        enabled: !_busy,
                        maxLength: 4000,
                        minLines: 3,
                        maxLines: 8,
                        decoration: const InputDecoration(
                          labelText: 'Teacher feedback',
                        ),
                      ),
                      FilledButton(
                        onPressed: _busy ? null : _save,
                        child: const Text('Save feedback'),
                      ),
                      const Text(
                        'Saving explicitly marks this take Reviewed. No automatic fluency score.',
                      ),
                    ],
                    AudioTakeHistory(snapshot: s),
                    if (canGrant)
                      OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () => _grantRetry(retry: pendingGrant),
                        child: Text(
                          pendingGrant ? 'Retry grant' : 'Allow another take',
                        ),
                      ),
                    if (_work == null &&
                        widget.task.readAloudMode == 'assessed')
                      const Text(
                        'Saved retry permissions are unavailable in this session.',
                      ),
                    if (s.errorCode != null) Text(s.errorMessage),
                    if (runtime.storageError != null)
                      Text(runtime.storageError!),
                  ],
                  if (_busy) const LinearProgressIndicator(),
                  if (_error != null) Text(_error!),
                ],
              ),
      ),
    );
  }
}
