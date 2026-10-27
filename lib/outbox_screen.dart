import 'package:flutter/material.dart';
import 'domain.dart';
import 'local_work.dart';
import 'screens.dart';
import 'downloads_screen.dart';
import 'submission_outbox.dart';

class OutboxScreen extends StatefulWidget {
  const OutboxScreen({
    super.key,
    required this.repository,
    required this.outbox,
  });
  final ReadingRepository repository;
  final SubmissionOutbox outbox;
  @override
  State<OutboxScreen> createState() => _OutboxScreenState();
}

class _OutboxScreenState extends State<OutboxScreen> {
  List<SavedWork> _records = [];
  String? _error;
  int _loadVersion = 0;
  @override
  void initState() {
    super.initState();
    widget.outbox.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    widget.outbox.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final version = ++_loadVersion;
    try {
      final rows = await widget.outbox.records();
      if (mounted && version == _loadVersion) {
        setState(() {
          _records = rows;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not read the submission queue. Try again.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Submission queue')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (widget.repository.isDemo)
          const Text('Demo queue: memory-only; restarting clears it.'),
        const Text(
          'Waiting to send means answers are saved on this device. Keep the app open to send when connected. Use Sync now to refresh later grading feedback.',
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: widget.outbox.syncing
              ? null
              : () => widget.outbox.sync(manual: true),
          icon: const Icon(Icons.sync),
          label: Text(widget.outbox.syncing ? 'Sending…' : 'Sync now'),
        ),
        if (_error != null) Text(_error!),
        if (widget.outbox.storageError != null)
          Text(widget.outbox.storageError!),
        if (_records.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text('No saved submissions on this device.'),
          ),
        for (final record in _records) _card(record),
      ],
    ),
  );
  Widget _card(SavedWork record) {
    OutboxEntry item;
    try {
      item = OutboxEntry.fromMap(record.value);
    } catch (_) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'Needs attention • ${record.id}\nThis saved submission cannot be read. It has been preserved.',
          ),
        ),
      );
    }
    final sending = widget.outbox.sendingId == item.id;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item.bundle.task.material.title,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(sending ? 'Sending…' : item.label),
            Text('Completed on this device: ${savedTime(item.completedAt)}'),
            if (item.receivedAt != null)
              Text(
                'Server receipt confirmed on this device: ${savedTime(item.receivedAt!)}',
              ),
            if (item.detail.isNotEmpty) Text(item.detail),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () async {
                    await Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ReadingScreen(
                          task: item.bundle.task,
                          repository: widget.repository,
                          offlineNotice:
                              'Saved submission. Answers are locked; check Submission queue for receipt status.',
                        ),
                      ),
                    );
                    if (mounted) await _load();
                  },
                  child: const Text('Read passage'),
                ),
                TextButton(
                  onPressed: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => QuizScreen(
                        task: item.bundle.task,
                        repository: widget.repository,
                        readOnly: true,
                      ),
                    ),
                  ),
                  child: const Text('Review answers'),
                ),
                if (item.status == 'blocked')
                  TextButton(
                    onPressed: widget.outbox.syncing
                        ? null
                        : () => widget.outbox.sync(manual: true, recheck: true),
                    child: const Text('Check again'),
                  ),
                if (item.bundle.result != null)
                  TextButton(
                    onPressed: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            ResultScreen(result: item.bundle.result!),
                      ),
                    ),
                    child: const Text('View result'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
