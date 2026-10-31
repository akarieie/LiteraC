import 'package:flutter/material.dart';
import 'domain.dart';
import 'offline_library.dart';
import 'screens.dart';
import 'ui_details.dart';

DownloadLibrary libraryFor(ReadingRepository repository, ReaderUser user) {
  final session = repository.downloadedWork;
  if (session == null || user.role != UserRole.student) {
    throw StateError('Downloads require a signed-in student.');
  }
  return DownloadLibrary(
    session: session,
    studentId: user.id,
    isActive: () => repository.downloadedWork?.scope == session.scope,
  );
}

String savedTime(DateTime time) => time.toLocal().toString().substring(0, 16);

class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({
    super.key,
    required this.repository,
    required this.user,
    this.embedded = false,
  });
  final ReadingRepository repository;
  final ReaderUser user;
  final bool embedded;
  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  late final DownloadLibrary _library = libraryFor(
    widget.repository,
    widget.user,
  );
  List<DownloadEntry> _entries = [];
  final _busy = <String>{};
  bool _loading = true;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final entries = await _library.list();
      if (mounted) {
        setState(() {
          _entries = entries;
          _loading = false;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error =
              'Could not read downloads. Check device storage and try again.';
        });
      }
    }
  }

  Future<void> _refresh(String id) async {
    if (_busy.contains(id)) return;
    setState(() => _busy.add(id));
    try {
      final fresh = await widget.repository.fetchDownload(id);
      await _library.save(fresh);
      await _load();
      if (mounted) message(context, 'Download and saved result updated.');
    } on FormatException catch (e) {
      if (mounted) message(context, e.message);
    } catch (_) {
      if (mounted) {
        message(
          context,
          'Refresh not confirmed. Connect to the internet and check that this activity is still available. Your saved copy was kept.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  Future<void> _remove(String id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this download?'),
        content: const Text(
          'Remove this saved copy? Answer drafts, reading position and unsent submissions stay on this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep download'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove download'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy.add(id));
    try {
      await _library.remove(id);
      await _load();
    } catch (_) {
      if (mounted) {
        message(context, 'Could not remove this download. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  Future<void> _open(String id, {bool result = false}) async {
    try {
      final d = await _library.open(id);
      if (!mounted) return;
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => result && d.result != null
              ? ResultScreen(result: d.result!, savedAt: d.savedAt)
              : ReadingScreen(
                  task: d.task,
                  repository: widget.repository,
                  allowQuiz: !d.task.submitted && d.result == null,
                  quizResult: d.result,
                  offlineNotice:
                      'Saved ${savedTime(d.savedAt)} · May be outdated.',
                ),
        ),
      );
      if (mounted) await _load();
    } catch (_) {
      if (mounted) {
        message(
          context,
          'This download cannot be opened. Remove it and download again when connected.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final body = _loading
        ? const Center(child: CircularProgressIndicator())
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(20),
              children: [
                Row(
                  children: [
                    const Expanded(child: Text('On this device')),
                    IconButton(
                      tooltip: 'About downloads',
                      icon: const Icon(Icons.info_outline),
                      onPressed: () => showUiDetails(
                        context,
                        'Downloads',
                        'Saved copies may be outdated. Refresh an activity online for its latest status and result. Removing a download keeps answer drafts and unsent submissions. Clearing app data or uninstalling removes local work.',
                      ),
                    ),
                  ],
                ),
                if (widget.repository.isDemo) const Text('Demo · Memory only'),
                if (_error != null) ...[
                  Text(_error!),
                  TextButton(onPressed: _load, child: const Text('Try again')),
                ] else if (_entries.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: Text(
                      'No downloads. Choose Save offline on an activity.',
                    ),
                  ),
                ..._entries.map((entry) {
                  final d = entry.download;
                  final busy = _busy.contains(entry.id);
                  if (d == null) {
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Unreadable download'),
                            const Text('Needs attention'),
                            TextButton(
                              onPressed: busy ? null : () => _remove(entry.id),
                              child: const Text('Remove download'),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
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
                                  d.task.material.title,
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                              ),
                              PopupMenuButton<String>(
                                key: Key('download-actions-${entry.id}'),
                                tooltip: 'Download options',
                                enabled: !busy,
                                onSelected: (value) {
                                  switch (value) {
                                    case 'read':
                                      _open(entry.id);
                                      break;
                                    case 'refresh':
                                      _refresh(entry.id);
                                      break;
                                    case 'remove':
                                      _remove(entry.id);
                                      break;
                                    case 'details':
                                      showUiDetails(
                                        context,
                                        'Download details',
                                        'Saved ${savedTime(d.savedAt)}. This copy may be outdated. Refresh online for the latest receipt and result.',
                                      );
                                      break;
                                  }
                                },
                                itemBuilder: (_) => [
                                  if (d.result != null)
                                    const PopupMenuItem(
                                      value: 'read',
                                      child: Text('Read passage'),
                                    ),
                                  const PopupMenuItem(
                                    value: 'refresh',
                                    child: Text('Refresh'),
                                  ),
                                  const PopupMenuItem(
                                    value: 'details',
                                    child: Text('Details'),
                                  ),
                                  const PopupMenuItem(
                                    value: 'remove',
                                    child: Text('Remove download'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          Text(
                            'Grade ${d.task.material.grade}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            d.result != null
                                ? 'Graded'
                                : d.task.submitted
                                ? 'Awaiting grading'
                                : 'Saved offline',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Saved copy · May be outdated',
                            style: TextStyle(fontSize: 12),
                          ),
                          const SizedBox(height: 14),
                          FilledButton(
                            onPressed: busy
                                ? null
                                : () =>
                                      _open(entry.id, result: d.result != null),
                            child: Text(
                              busy
                                  ? 'Working…'
                                  : d.result != null
                                  ? 'View result'
                                  : 'Read',
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),
          );
    return widget.embedded
        ? body
        : Scaffold(
            appBar: AppBar(title: const Text('Downloads')),
            body: body,
          );
  }
}
