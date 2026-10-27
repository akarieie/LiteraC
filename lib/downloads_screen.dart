import 'package:flutter/material.dart';
import 'domain.dart';
import 'offline_library.dart';
import 'screens.dart';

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
  });
  final ReadingRepository repository;
  final ReaderUser user;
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
          'Remove the downloaded passage and saved result from this device. Your answer draft and reading position will be kept.',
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
                  offlineNotice:
                      'Downloaded ${savedTime(d.savedAt)}. This copy may be outdated. Answers save on this device; queued submissions send while the app is open and connected.',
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Downloads')),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text(
                'Available on this device. Saved copies may be outdated; use Refresh while connected for current receipt status and results.',
              ),
              if (widget.repository.isDemo)
                const Text('Demo downloads are kept in memory only.'),
              const SizedBox(height: 8),
              const Text(
                'Clearing app data or uninstalling removes downloads and unsent drafts.',
              ),
              const SizedBox(height: 16),
              if (_error != null) ...[
                Text(_error!),
                TextButton(onPressed: _load, child: const Text('Try again')),
              ] else if (_entries.isEmpty)
                const Text(
                  'No downloads yet. Use Download for offline beside an assigned activity while connected.',
                ),
              ..._entries.map((entry) {
                final d = entry.download;
                final busy = _busy.contains(entry.id);
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          d?.task.material.title ?? 'Unreadable download',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (d != null) ...[
                          Text(
                            'Downloaded ${savedTime(d.savedAt)} • Grade ${d.task.material.grade}',
                          ),
                          if (d.task.submitted && d.result == null)
                            const Text(
                              'Saved status: awaiting teacher grading. Refresh for updates.',
                            ),
                          Wrap(
                            spacing: 8,
                            children: [
                              FilledButton(
                                onPressed: busy ? null : () => _open(entry.id),
                                child: const Text('Read offline'),
                              ),
                              if (d.result != null)
                                OutlinedButton(
                                  onPressed: busy
                                      ? null
                                      : () => _open(entry.id, result: true),
                                  child: const Text('Saved result'),
                                ),
                              TextButton.icon(
                                onPressed: busy
                                    ? null
                                    : () => _refresh(entry.id),
                                icon: const Icon(Icons.refresh),
                                label: Text(
                                  busy ? 'Working…' : 'Refresh online',
                                ),
                              ),
                            ],
                          ),
                        ] else
                          const Text(
                            'Could not verify this copy. Remove it and download again; other downloads are unaffected.',
                          ),
                        TextButton.icon(
                          onPressed: busy ? null : () => _remove(entry.id),
                          icon: const Icon(Icons.delete_outline),
                          label: const Text('Remove from device'),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ],
          ),
  );
}
