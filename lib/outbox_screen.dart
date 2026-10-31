import 'package:flutter/material.dart';
import 'domain.dart';
import 'local_work.dart';
import 'screens.dart';
import 'downloads_screen.dart';
import 'submission_outbox.dart';
import 'ui_details.dart';
import 'read_aloud_scope.dart';

class OutboxScreen extends StatefulWidget {
  const OutboxScreen({
    super.key,
    required this.repository,
    required this.outbox,
    this.embedded = false,
  });
  final ReadingRepository repository;
  final SubmissionOutbox outbox;
  final bool embedded;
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

  void _review(OutboxEntry item) => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => QuizScreen(
        task: item.bundle.task,
        repository: widget.repository,
        readOnly: true,
      ),
    ),
  );
  void _result(OutboxEntry item) => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => ResultScreen(result: item.bundle.result!),
    ),
  );
  Future<void> _read(OutboxEntry item) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => ReadingScreen(
          task: item.bundle.task,
          repository: widget.repository,
          offlineNotice: 'Saved submission · Answers locked.',
        ),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final body = ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          children: [
            Expanded(child: Text('${_records.length} saved submissions')),
            IconButton(
              tooltip: 'About submissions',
              icon: const Icon(Icons.info_outline),
              onPressed: () => showUiDetails(
                context,
                'Submissions',
                'Waiting to send: saved on this device. Keep the app open to send when connected, or choose Sync now. Awaiting grading: the server received your answers. Sync now also refreshes later grading. Unsent work stays until confirmed. Clearing app data or uninstalling can remove unsent work.',
              ),
            ),
          ],
        ),
        if (widget.repository.isDemo) const Text('Demo · Memory only'),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: widget.outbox.syncing
                ? null
                : () async {
                    await Future.wait([
                      widget.outbox.sync(manual: true),
                      if (readAloudFor(widget.repository) case final audio?)
                        audio.syncNow(),
                    ]);
                  },
            icon: const Icon(Icons.sync),
            label: Text(widget.outbox.syncing ? 'Sending…' : 'Sync now'),
          ),
        ),
        const SizedBox(height: 12),
        if (_error != null) Text(_error!),
        if (widget.outbox.storageError != null)
          Text(widget.outbox.storageError!),
        if (_records.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Text('No saved submissions.'),
          ),
        for (final record in _records) _card(record),
      ],
    );
    return widget.embedded
        ? body
        : Scaffold(
            appBar: AppBar(title: const Text('Submissions')),
            body: body,
          );
  }

  Widget _card(SavedWork record) {
    OutboxEntry item;
    try {
      item = OutboxEntry.fromMap(record.value);
    } catch (_) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Needs attention'),
              const Text('Unreadable submission. Saved data was kept.'),
              TextButton(
                onPressed: () => showUiDetails(
                  context,
                  'Submission details',
                  'Reference: ${record.id}. This saved submission could not be read. It has not been deleted.',
                ),
                child: const Text('Details'),
              ),
            ],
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
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    item.bundle.task.material.title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                PopupMenuButton<String>(
                  key: Key('submission-actions-${item.id}'),
                  tooltip: 'Submission options',
                  onSelected: (value) {
                    switch (value) {
                      case 'read':
                        _read(item);
                        break;
                      case 'answers':
                        _review(item);
                        break;
                      case 'retry':
                        widget.outbox.sync(manual: true, recheck: true);
                        break;
                      case 'details':
                        showUiDetails(
                          context,
                          'Submission details',
                          'Completed on this device: ${savedTime(item.completedAt)}${item.receivedAt == null ? '' : '\nReceipt confirmed on this device: ${savedTime(item.receivedAt!)}'}${item.detail.isEmpty ? '' : '\n${item.detail}'}\nUse Sync now for current grading.',
                        );
                        break;
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'read',
                      child: Text('Read passage'),
                    ),
                    if (item.bundle.result != null)
                      const PopupMenuItem(
                        value: 'answers',
                        child: Text('Review answers'),
                      ),
                    if (item.status == 'blocked')
                      const PopupMenuItem(
                        value: 'retry',
                        child: Text('Check again'),
                      ),
                    const PopupMenuItem(
                      value: 'details',
                      child: Text('Details'),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              sending ? 'Sending…' : item.label,
              style: TextStyle(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (item.received)
              const Text(
                'Saved status · Sync for updates',
                style: TextStyle(fontSize: 12),
              ),
            if (item.detail.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(item.detail),
              ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: () =>
                  item.bundle.result == null ? _review(item) : _result(item),
              child: Text(
                item.bundle.result == null ? 'Review' : 'View result',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
