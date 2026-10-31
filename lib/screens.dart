import 'dart:async';
import 'package:flutter/material.dart';
import 'domain.dart';
import 'practice.dart';
import 'core_widgets.dart';
import 'account_screen.dart';
import 'local_work.dart';
import 'work_models.dart';
import 'downloads_screen.dart';
import 'offline_library.dart';
import 'outbox_scope.dart';
import 'saved_work_screen.dart';
import 'ui_details.dart';
import 'submission_outbox.dart';
import 'read_aloud_runtime.dart';
import 'read_aloud_scope.dart';
import 'read_aloud_panel.dart';

void message(BuildContext context, Object text) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$text')));
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.repository, required this.user});
  final ReadingRepository repository;
  final ReaderUser user;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  SubmissionOutbox? _outbox;
  ReadAloudRuntime? _audio;
  Future<void> _audioReady = Future.value();
  bool _foreground = true;
  int _scopeVersion = 0;
  void _audioChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _restoreAudio(ReadAloudRuntime? audio) async {
    await audio?.restore();
    if (mounted && identical(_audio, audio)) audio?.setForeground(_foreground);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _audio?.setForeground(_foreground);
    if (state == AppLifecycleState.resumed) {
      _outbox?.start();
    } else {
      _outbox?.pause();
    }
  }

  int tab = 0;
  late ReaderUser user = widget.user;
  bool _loggingOut = false;
  bool _allowExit = false;
  String taskFilter = 'All';
  int? materialGrade;
  String materialQuery = '';
  final materialSearch = TextEditingController();
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    detachOutbox(widget.repository, _outbox);
    _audio?.removeListener(_audioChanged);
    unawaited(detachReadAloud(widget.repository, _audio));
    materialSearch.dispose();
    super.dispose();
  }

  bool loading = true;
  String? error;
  List<ReadingTask> tasks = [];
  List<ReadingResult> results = [];
  List<ReadingMaterial> materials = [];
  List<ClassRoom> classes = [];
  List<Map<String, String>> requests = [];
  Set<String> _startedTasks = {};
  bool get teacher => user.role == UserRole.teacher;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _outbox = attachOutbox(widget.repository, user);
    _outbox?.start();
    _audio = attachReadAloud(widget.repository, user);
    _audio?.addListener(_audioChanged);
    _audioReady = _restoreAudio(_audio);
    refresh();
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.id != widget.user.id ||
        oldWidget.repository != widget.repository) {
      final scopeVersion = ++_scopeVersion;
      detachOutbox(oldWidget.repository, _outbox);
      _audio?.removeListener(_audioChanged);
      final previous = _audio;
      user = widget.user;
      _audio = null;
      _audioReady = () async {
        await detachReadAloud(oldWidget.repository, previous);
        if (!mounted || scopeVersion != _scopeVersion) return;
        _audio = attachReadAloud(widget.repository, user);
        _audio?.addListener(_audioChanged);
        await _restoreAudio(_audio);
      }();
      _outbox = attachOutbox(widget.repository, user);
      _outbox?.start();
      refresh();
    }
  }

  int _refreshVersion = 0;
  Set<String> _audioUnknown = {};
  Future<void> refresh() async {
    final version = ++_refreshVersion;
    final repository = widget.repository;
    final accountId = user.id;
    bool current() =>
        mounted &&
        version == _refreshVersion &&
        identical(widget.repository, repository) &&
        user.id == accountId;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      await _audioReady;
      if (!current()) return;
      final t = await repository.tasks();
      final r = await repository.results();
      final m = teacher ? await repository.materials() : <ReadingMaterial>[];
      final c = teacher ? await repository.classes() : <ClassRoom>[];
      final j = teacher
          ? await repository.joinRequests()
          : <Map<String, String>>[];
      final started = <String>{};
      if (!teacher) {
        try {
          final session = repository.localWork;
          for (final kind in ['reading', 'quiz']) {
            for (final work in await session?.list(kind) ?? <SavedWork>[]) {
              if (t.any(
                (task) =>
                    task.id == work.id &&
                    work.value['signature'] == taskSignature(task),
              )) {
                started.add(work.id);
              }
            }
          }
        } catch (_) {
          /* Local storage failures must not hide assigned cloud work. */
        }
      }
      if (!current()) return;
      setState(() {
        _startedTasks = started;
        tasks = t;
        results = r;
        materials = m;
        classes = c;
        requests = j;
        _audioUnknown = t
            .where((task) => !teacher && task.readAloudMode != null)
            .map((task) => task.id)
            .toSet();
        loading = false;
      });
      final audio = _audio;
      unawaited(() async {
        for (final task in t.where(
          (task) => !teacher && task.readAloudMode != null,
        )) {
          if (!current() ||
              !identical(_audio, audio) ||
              audio == null ||
              !audio.active) {
            return;
          }
          if (audio.recording) continue;
          await audio.load(task);
          if (!current() || !identical(_audio, audio) || !audio.active) return;
          if (!audio.recording &&
              audio.snapshot(task.id).history != null &&
              audio.snapshot(task.id).errorCode == null &&
              audio.available) {
            setState(() => _audioUnknown.remove(task.id));
          }
        }
      }());
    } catch (_) {
      if (current()) {
        setState(() {
          loading = false;
          error =
              'Could not load your data. Check the connection and try again.';
        });
      }
    }
  }

  Future<void> action(Future<void> Function() fn) async {
    try {
      await fn();
      if (mounted) {
        await refresh();
      }
    } catch (e) {
      if (mounted) {
        message(context, practiceError(e));
      }
    }
  }

  Future<String?> ask(String title, String label) async {
    return showDialog<String>(
      context: context,
      builder: (_) => TextPromptDialog(title: title, label: label),
    );
  }

  String _status(ReadingTask task) {
    if (task.readAloudMode != null && _audioUnknown.contains(task.id)) {
      return 'Recording status unknown';
    }
    if (task.readAloudMode != null &&
        (_hasQuizResult(task) || task.submitted) &&
        !(_audio?.snapshot(task.id).received ?? false)) {
      return _audio?.snapshot(task.id).retakePending == true
          ? 'Retake pending'
          : 'Recording pending';
    }
    final status = taskStatus(task, results, DateTime.now());
    return status == 'To do' && _startedTasks.contains(task.id)
        ? 'In progress'
        : status;
  }

  bool _hasQuizResult(ReadingTask t) =>
      results.any((r) => r.assignmentId == t.id && r.studentId == t.studentId);
  bool completed(ReadingTask t) =>
      _hasQuizResult(t) &&
      !_audioUnknown.contains(t.id) &&
      (t.readAloudMode == null || (_audio?.snapshot(t.id).received ?? false));
  Future<void> _logout({bool confirmed = false}) async {
    if (_loggingOut) {
      return;
    }
    if (!confirmed && !await confirmLogout(context)) {
      return;
    }
    if (!mounted) {
      return;
    }
    setState(() => _loggingOut = true);
    try {
      _outbox?.pause();
      await _audio?.deactivate();
      await widget.repository.signOut();
      if (!mounted) {
        return;
      }
      setState(() => _allowExit = true);
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) {
        Navigator.pop(context);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _loggingOut = false);
        _outbox?.start();
        _audio?.removeListener(_audioChanged);
        await detachReadAloud(widget.repository, _audio);
        if (!mounted) return;
        _audio = attachReadAloud(widget.repository, user);
        _audio?.addListener(_audioChanged);
        _audioReady = _restoreAudio(_audio);
        message(context, 'Could not log out. Please try again.');
      }
    }
  }

  Future<void> _openAccount() async {
    if (_loggingOut) {
      return;
    }
    final logout = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => AccountScreen(
          repository: widget.repository,
          user: user,
          onProfileChanged: (updated) {
            if (mounted) {
              setState(() => user = updated);
            }
          },
        ),
      ),
    );
    if (logout == true && mounted) {
      await _logout(confirmed: true);
    }
  }

  final _downloading = <String>{};

  Future<void> _download(ReadingTask task) async {
    if (_downloading.contains(task.id)) return;
    setState(() => _downloading.add(task.id));
    try {
      final library = libraryFor(widget.repository, user);
      final bundle = await widget.repository.fetchDownload(task.id);
      await library.save(bundle, replaceContent: true);
      if (mounted) {
        message(context, 'Saved offline. Open Saved work.');
      }
    } catch (_) {
      if (mounted) {
        message(
          context,
          'Download not confirmed. Check your connection, activity access and device storage.',
        );
      }
    } finally {
      if (mounted) setState(() => _downloading.remove(task.id));
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _allowExit,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop && !_loggingOut && tab != 0) {
        setState(() => tab = 0);
      }
    },
    child: Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Row(
          children: [
            if (MediaQuery.sizeOf(context).width >= 360) ...[
              Image.asset(
                'assets/branding/logo.png',
                width: 40,
                height: 40,
                semanticLabel: 'LiteraC logo',
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'LiteraC',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    teacher ? 'Teacher' : 'Student',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF647570),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Account',
            onPressed: _loggingOut ? null : _openAccount,
            icon: const Icon(Icons.account_circle_outlined),
          ),
        ],
      ),
      body: AbsorbPointer(
        absorbing: _loggingOut,
        child: Column(
          children: [
            if (widget.repository.isDemo)
              Container(
                width: double.infinity,
                color: const Color(0xFFFFF2D6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: const Text(
                  'Demo · Sample data',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: Color(0xFF785A21)),
                ),
              ),
            if (widget.repository.offlineProfileVerifiedAt != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: DetailNotice(
                  label:
                      'Offline · Verified ${savedTime(widget.repository.offlineProfileVerifiedAt!)}',
                  details:
                      'Open Saved work for downloaded activities. This profile was last verified at ${savedTime(widget.repository.offlineProfileVerifiedAt!)}. Access changes cannot be checked offline.',
                ),
              ),
            if (_loggingOut) const LinearProgressIndicator(),
            Expanded(
              child: !teacher && tab == 1
                  ? SavedWorkScreen(repository: widget.repository, user: user)
                  : loading
                  ? const Center(child: CircularProgressIndicator())
                  : error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.cloud_off_outlined,
                              size: 48,
                              color: Color(0xFF6C7A84),
                            ),
                            const SizedBox(height: 16),
                            Text(error!, textAlign: TextAlign.center),
                            TextButton(
                              onPressed: refresh,
                              child: const Text('Try again'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: refresh,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                        children: content(),
                      ),
                    ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: _loggingOut
            ? null
            : (i) => setState(() => tab = i),
        destinations: teacher
            ? const [
                NavigationDestination(
                  icon: Icon(Icons.groups_outlined),
                  selectedIcon: Icon(Icons.groups),
                  label: 'Classes',
                ),
                NavigationDestination(
                  icon: Icon(Icons.library_books_outlined),
                  selectedIcon: Icon(Icons.library_books),
                  label: 'Materials',
                ),
                NavigationDestination(
                  icon: Icon(Icons.insights_outlined),
                  selectedIcon: Icon(Icons.insights),
                  label: 'Students',
                ),
              ]
            : const [
                NavigationDestination(
                  icon: Icon(Icons.menu_book_outlined),
                  selectedIcon: Icon(Icons.menu_book),
                  label: 'Reading',
                ),
                NavigationDestination(
                  icon: Icon(Icons.download_outlined),
                  selectedIcon: Icon(Icons.download),
                  label: 'Saved work',
                ),
                NavigationDestination(
                  icon: Icon(Icons.insights_outlined),
                  selectedIcon: Icon(Icons.insights),
                  label: 'Progress',
                ),
              ],
      ),
    ),
  );
  Widget heading(String title) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [Text(title, style: Theme.of(context).textTheme.headlineSmall)],
    ),
  );
  List<Widget> content() {
    if (teacher) return teacherContent();
    if (tab == 2) {
      return [heading('Your progress'), CoreProgressPanel(results: results)];
    }
    return [
      Text(
        'Hello, ${user.name}.',
        style: Theme.of(context).textTheme.headlineMedium,
      ),
      const SizedBox(height: 6),
      const Text('Ready for your next read?'),
      const SizedBox(height: 22),
      Row(
        children: [
          Expanded(
            child: Text(
              taskFilter == 'All' ? 'Your reading' : taskFilter,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Filter activities',
            onSelected: (v) => setState(() => taskFilter = v),
            itemBuilder: (_) =>
                [
                      'All',
                      'To do',
                      'In progress',
                      'Awaiting grading',
                      'Overdue',
                      'Completed',
                      'Recording pending',
                      'Retake pending',
                      'Recording status unknown',
                    ]
                    .map(
                      (v) => CheckedPopupMenuItem(
                        value: v,
                        checked: taskFilter == v,
                        child: Text(v),
                      ),
                    )
                    .toList(),
            child: const Padding(
              padding: EdgeInsets.all(12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.filter_list, size: 20),
                  SizedBox(width: 6),
                  Text('Filter'),
                ],
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      ...studentTaskCards(),
      const SizedBox(height: 16),
      OutlinedButton.icon(
        onPressed: () async {
          final code = await ask('Join class', 'Class code');
          if (code == null) return;
          await action(() async {
            await widget.repository.requestJoin(code);
            if (mounted) {
              message(context, 'Request sent. Awaiting teacher approval.');
            }
          });
        },
        icon: const Icon(Icons.group_add_outlined),
        label: const Text('Join class'),
      ),
    ];
  }

  Future<void> _openTask(ReadingTask task) async {
    if (task.readAloudMode != null) {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => ReadingScreen(
            task: task,
            repository: widget.repository,
            allowQuiz: !_hasQuizResult(task) && !task.submitted,
            quizResult: results
                .where(
                  (r) =>
                      r.assignmentId == task.id &&
                      r.studentId == task.studentId,
                )
                .firstOrNull,
          ),
        ),
      );
    } else if (completed(task)) {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => ResultScreen(
            result: results.firstWhere(
              (r) => r.assignmentId == task.id && r.studentId == task.studentId,
            ),
          ),
        ),
      );
    } else if (task.submitted) {
      message(context, 'Awaiting teacher grading.');
    } else {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) =>
              ReadingScreen(task: task, repository: widget.repository),
        ),
      );
    }
    if (mounted) await refresh();
  }

  List<Widget> studentTaskCards() {
    final visible =
        tasks
            .where((t) => taskFilter == 'All' || _status(t) == taskFilter)
            .toList()
          ..sort(
            (a, b) => (a.dueAt ?? DateTime(2200)).compareTo(
              b.dueAt ?? DateTime(2200),
            ),
          );
    if (visible.isEmpty) {
      return [
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 20),
          child: Text('No activities in this view.'),
        ),
      ];
    }
    return visible.indexed.map((entry) {
      final task = entry.$2;
      final meta =
          'Grade ${task.material.grade} · ${_status(task)}${task.dueAt == null ? '' : ' · Due ${calendarDate(task.dueAt!)}'}';
      final menu = PopupMenuButton<String>(
        key: Key('task-actions-${task.id}'),
        tooltip: 'Activity options',
        enabled: !_downloading.contains(task.id),
        onSelected: (_) => _download(task),
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'download', child: Text('Save offline')),
        ],
      );
      if (entry.$1 == 0) {
        return Card(
          color: const Color(0xFFF5DFCF),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(meta, style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 12),
                Text(
                  task.material.title,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton(
                          onPressed: () => _openTask(task),
                          child: Text(
                            task.readAloudMode != null &&
                                    (_hasQuizResult(task) || task.submitted)
                                ? 'Open activity'
                                : completed(task)
                                ? 'View result'
                                : task.submitted
                                ? 'Status'
                                : _startedTasks.contains(task.id)
                                ? 'Continue'
                                : 'Read',
                          ),
                        ),
                      ),
                    ),
                    menu,
                  ],
                ),
              ],
            ),
          ),
        );
      }
      return Card(
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 10,
          ),
          title: Text(task.material.title),
          subtitle: Text(meta),
          trailing: menu,
          onTap: () => _openTask(task),
        ),
      );
    }).toList();
  }

  Future<void> _assignClass(ClassRoom room) async {
    final chosen = await showModalBottomSheet<ReadingMaterial>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        builder: (_, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Choose reading',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (materials.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Text('Create a material in Materials first.'),
              ),
            ...materials.map(
              (material) => ListTile(
                title: Text(material.title),
                subtitle: Text('Grade ${material.grade}'),
                onTap: () => Navigator.pop(context, material),
              ),
            ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    final assigned = await showAssignmentDialog(
      context,
      repository: widget.repository,
      material: chosen,
      classes: [room],
    );
    if (assigned && mounted) await refresh();
  }

  Future<void> _openClass(ClassRoom room) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .6,
        minChildSize: .3,
        builder: (_, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.all(24),
          children: [
            Text(room.name, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            Text('${room.students.length} students'),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(sheetContext);
                _assignClass(room);
              },
              icon: const Icon(Icons.add),
              label: const Text('Assign reading'),
            ),
            const SizedBox(height: 22),
            Text('Class code', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            SelectableText(room.code),
            const SizedBox(height: 22),
            Text(
              'Join requests',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (!requests.any((r) => r['classId'] == room.id))
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('No requests.'),
              ),
            ...requests
                .where((r) => r['classId'] == room.id)
                .map(
                  (r) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(r['name'] ?? 'Student'),
                    trailing: TextButton(
                      onPressed: () async {
                        Navigator.pop(sheetContext);
                        await action(
                          () => widget.repository.approveJoin(
                            room.id,
                            r['studentId']!,
                          ),
                        );
                      },
                      child: const Text('Approve'),
                    ),
                  ),
                ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => Navigator.pop(sheetContext),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> teacherContent() {
    if (tab == 1) {
      final visible = materials
          .where(
            (m) =>
                (materialGrade == null || m.grade == materialGrade) &&
                m.title.toLowerCase().contains(materialQuery.toLowerCase()),
          )
          .toList();
      return [
        heading('Materials'),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        MaterialEditor(repository: widget.repository),
                  ),
                );
                if (mounted) {
                  await refresh();
                }
              },
              icon: const Icon(Icons.add),
              label: const Text('New'),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                await Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        MaterialDraftsScreen(repository: widget.repository),
                  ),
                );
                if (mounted) {
                  await refresh();
                }
              },
              icon: const Icon(Icons.drafts_outlined),
              label: const Text('Drafts'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          controller: materialSearch,
          onChanged: (value) => setState(() => materialQuery = value),
          decoration: const InputDecoration(
            labelText: 'Search materials',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          isExpanded: true,
          initialValue: materialGrade ?? 0,
          decoration: const InputDecoration(labelText: 'Grade'),
          items: [
            const DropdownMenuItem(value: 0, child: Text('All grades')),
            ...[
              7,
              8,
              9,
              10,
            ].map((g) => DropdownMenuItem(value: g, child: Text('Grade $g'))),
          ],
          onChanged: (g) => setState(() => materialGrade = g == 0 ? null : g),
        ),
        const SizedBox(height: 12),
        if (visible.isEmpty)
          const Text(
            'No matching materials. Create a passage or change the filter.',
          ),
        ...visible.map(
          (m) => Card(
            child: ListTile(
              title: Text(m.title),
              subtitle: Text('Grade ${m.grade} · ${m.difficulty}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                await Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (previewContext) => MaterialPreviewScreen(
                      material: m,
                      onAssign: () async {
                        final assigned = await showAssignmentDialog(
                          previewContext,
                          repository: widget.repository,
                          material: m,
                          classes: classes,
                        );
                        if (assigned && previewContext.mounted) {
                          Navigator.pop(previewContext);
                        }
                      },
                    ),
                  ),
                );
                if (mounted) {
                  await refresh();
                }
              },
            ),
          ),
        ),
      ];
    }
    if (tab == 0) {
      return [
        heading('Your classes'),
        FilledButton.icon(
          onPressed: () async {
            final name = await ask('Create class', 'Class name');
            if (name != null) {
              await action(() => widget.repository.createClass(name));
            }
          },
          icon: const Icon(Icons.add),
          label: const Text('Create class'),
        ),
        const SizedBox(height: 12),
        ...classes.map(
          (room) => Card(
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 18,
                vertical: 10,
              ),
              leading: const Icon(Icons.groups_outlined),
              title: Text(room.name),
              subtitle: Text(
                '${room.students.length} students${requests.any((r) => r['classId'] == room.id) ? ' · Join requests' : ''}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _openClass(room),
            ),
          ),
        ),
        if (classes.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Text('No classes yet.'),
          ),
      ];
    }
    if (tab == 2) {
      final ids = {
        ...classes.expand((c) => c.students),
        ...results.map((r) => r.studentId),
      };
      return [
        heading('Student progress'),
        if (ids.isEmpty) const Text('Your enrolled students will appear here.'),
        ...ids.map((id) {
          final rooms = classes.where((c) => c.students.contains(id)).toList();
          final name = rooms.isEmpty ? id : rooms.first.studentName(id);
          return Card(
            child: ListTile(
              title: Text(name),
              subtitle: Text(
                '${results.where((r) => r.studentId == id).length} activities completed',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                await Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => StudentDetailScreen(
                      repository: widget.repository,
                      studentId: id,
                      name: name,
                      classes: rooms,
                      materials: materials,
                    ),
                  ),
                );
                if (mounted) {
                  await refresh();
                }
              },
            ),
          );
        }),
      ];
    }
    return const [];
  }
}

class ReadingScreen extends StatefulWidget {
  const ReadingScreen({
    super.key,
    required this.task,
    required this.repository,
    this.allowQuiz = true,
    this.offlineNotice,
    this.quizResult,
  });
  final ReadingTask task;
  final ReadingRepository repository;
  final bool allowQuiz;
  final String? offlineNotice;
  final ReadingResult? quizResult;
  @override
  State<ReadingScreen> createState() => _ReadingScreenState();
}

class _ReadingScreenState extends State<ReadingScreen>
    with WidgetsBindingObserver {
  late final ReadAloudRuntime? _audio = widget.task.readAloudMode == null
      ? null
      : readAloudFor(widget.repository);
  bool _allowReaderExit = false, _leavingReader = false;
  void _audioChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _stopAudio() async {
    await _audio?.stopCapture();
    await _audio?.clearPlayback();
  }

  Future<void> _leaveReader() async {
    if (_leavingReader) return;
    _leavingReader = true;
    await _stopAudio();
    await _persistReading();
    if (!mounted) return;
    setState(() => _allowReaderExit = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.pop(context);
  }

  double size = 18, _position = 0;
  final _scroll = ScrollController();
  Timer? _saveTimer;
  late final WorkSession? _work = widget.repository.localWork;
  bool _loadingWork = true, _closing = false;
  String _workStatus = 'Saving your place on this device';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _audio?.addListener(_audioChanged);
    _audio?.load(widget.task);
    _restoreReading();
  }

  Future<void> _restoreReading() async {
    try {
      final value = ReadingWork.restore(
        await _work?.read('reading', widget.task.id),
        widget.task,
      );
      if (!mounted) {
        return;
      }
      if (value != null) {
        size = value.textSize;
        _position = value.position;
      }
      setState(() {
        _loadingWork = false;
        _workStatus = _work == null
            ? 'Saving is unavailable in this session.'
            : value == null
            ? 'Saves on this device.'
            : 'Place restored.';
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) {
          return;
        }
        _scroll.jumpTo(_position.clamp(0, _scroll.position.maxScrollExtent));
        _scroll.addListener(_readingChanged);
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loadingWork = false;
          _workStatus =
              'Could not restore your saved place. You can still read.';
        });
      }
      _scroll.addListener(_readingChanged);
    }
  }

  void _readingChanged() {
    if (_loadingWork || _closing) {
      return;
    }
    if (_scroll.hasClients) _position = _scroll.offset;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 200), _persistReading);
  }

  Future<void> _persistReading() async {
    _saveTimer?.cancel();
    if (_work == null || _loadingWork) {
      return;
    }
    try {
      await _work.write(
        'reading',
        widget.task.id,
        ReadingWork(_position, size).toMap(widget.task),
      );
      if (mounted && !_closing) {
        setState(() => _workStatus = 'Place saved.');
      }
    } catch (_) {
      if (mounted && !_closing) {
        setState(
          () => _workStatus =
              'Could not save your place. Keep the app open and try again.',
        );
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _persistReading();
      _audio?.setForeground(false);
    } else {
      _audio?.setForeground(true);
    }
  }

  @override
  void dispose() {
    _closing = true;
    _audio?.removeListener(_audioChanged);
    unawaited(_stopAudio());
    _saveTimer?.cancel();
    _persistReading();
    WidgetsBinding.instance.removeObserver(this);
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.task.material;
    return PopScope(
      canPop: _allowReaderExit,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) unawaited(_leaveReader());
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Reading')),
        body: _loadingWork
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                controller: _scroll,
                padding: const EdgeInsets.all(24),
                children: [
                  if (widget.offlineNotice != null) ...[
                    Text(widget.offlineNotice!),
                    const SizedBox(height: 12),
                  ],
                  Text(
                    'Grade ${m.grade}',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 12),
                  if (widget.task.dueAt != null)
                    Text('Due ${calendarDate(widget.task.dueAt!)}'),
                  Text(
                    m.title,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  if (widget.task.readAloudMode != null)
                    ReadAloudPanel(
                      task: widget.task,
                      runtime: _audio,
                      demo: widget.repository.isDemo,
                    ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Text('Text size'),
                      Expanded(
                        child: Slider(
                          value: size,
                          min: 16,
                          max: 28,
                          divisions: 6,
                          label: '${size.round()}',
                          onChanged: (v) {
                            setState(() => size = v);
                            _readingChanged();
                          },
                        ),
                      ),
                    ],
                  ),
                  Text(
                    _workStatus,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    m.passage,
                    style: TextStyle(fontSize: size, height: 1.7),
                  ),
                  const SizedBox(height: 24),
                  if (m.vocabulary.isNotEmpty) ...[
                    Text(
                      'Words to know',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    ...m.vocabulary.entries.map(
                      (e) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(e.key),
                        subtitle: Text(e.value),
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  if (!widget.allowQuiz)
                    const Text(
                      'Review questions here. Refresh the activity online for the latest submission status.',
                    ),
                  if (widget.quizResult != null)
                    OutlinedButton(
                      onPressed: () async {
                        await _stopAudio();
                        if (!context.mounted) return;
                        await Navigator.push<void>(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                ResultScreen(result: widget.quizResult!),
                          ),
                        );
                      },
                      child: const Text('View quiz result'),
                    ),
                  if (widget.allowQuiz &&
                      widget.task.readAloudMode != null &&
                      !(_audio?.snapshot(widget.task.id).quizEligible ?? false))
                    const Text('Save a usable recording to start the quiz.'),
                  FilledButton(
                    onPressed:
                        widget.allowQuiz &&
                            widget.task.readAloudMode != null &&
                            !(_audio?.snapshot(widget.task.id).quizEligible ??
                                false)
                        ? null
                        : () async {
                            await _stopAudio();
                            await _persistReading();
                            if (!context.mounted) {
                              return;
                            }
                            final done = await Navigator.push<bool>(
                              context,
                              MaterialPageRoute(
                                builder: (_) => QuizScreen(
                                  task: widget.task,
                                  repository: widget.repository,
                                  readOnly: !widget.allowQuiz,
                                ),
                              ),
                            );
                            if (done == true && context.mounted) {
                              await _leaveReader();
                            }
                          },
                    child: Text(
                      widget.allowQuiz ? 'Start quiz' : 'Review questions',
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class QuizScreen extends StatefulWidget {
  const QuizScreen({
    super.key,
    required this.task,
    required this.repository,
    this.readOnly = false,
  });
  final ReadingTask task;
  final ReadingRepository repository;
  final bool readOnly;
  @override
  State<QuizScreen> createState() => _QuizScreenState();
}

class _QuizScreenState extends State<QuizScreen> with WidgetsBindingObserver {
  bool _queued = false;
  bool get _locked => widget.readOnly || _queued;
  late final List<int> answers;
  late String submissionId;
  bool busy = false, _loadingDraft = true, _closingDraft = false;
  late final WorkSession? _work = widget.repository.localWork;
  String _draftStatus = 'Answers are saved on this device.';
  int _revision = 0;
  @override
  void initState() {
    super.initState();
    answers = List.filled(widget.task.material.questions.length, -1);
    submissionId = '${widget.task.id}-${DateTime.now().microsecondsSinceEpoch}';
    WidgetsBinding.instance.addObserver(this);
    _restoreQuiz();
  }

  Future<void> _restoreQuiz() async {
    try {
      final queued = await outboxFor(widget.repository)?.read(widget.task.id);
      if (queued != null) {
        if (!mounted) return;
        setState(() {
          _queued = true;
          answers.setAll(0, queued.answers);
          submissionId = queued.localId;
          _draftStatus = '${queued.label} · Answers locked';
          _loadingDraft = false;
        });
        return;
      }
      final draft = QuizWork.restore(
        await _work?.read('quiz', widget.task.id),
        widget.task,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        if (draft != null) {
          answers.setAll(0, draft.answers);
          submissionId = draft.submissionId;
          _draftStatus = 'Answers restored.';
        }
        if (_work == null) {
          _draftStatus = 'Saving is unavailable in this session.';
        }
        _loadingDraft = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loadingDraft = false;
          _queued = outboxFor(widget.repository) != null;
          _draftStatus =
              'Could not check saved submission status. Reopen this quiz before submitting.';
        });
      }
    }
  }

  Future<void> _persistQuiz() async {
    if (_locked || _work == null || _loadingDraft || _closingDraft) {
      return;
    }
    final revision = _revision;
    try {
      await _work.write(
        'quiz',
        widget.task.id,
        QuizWork(List<int>.of(answers), submissionId).toMap(widget.task),
      );
      if (mounted && !_closingDraft && revision == _revision) {
        setState(() => _draftStatus = 'Saved on this device · Not submitted');
      }
    } catch (_) {
      if (mounted && !_closingDraft) {
        setState(
          () => _draftStatus =
              'Could not save this draft. Keep the quiz open or submit while online.',
        );
      }
    }
  }

  Future<void> _cacheDownloadReceipt(ReadingResult? result) async {
    final session = widget.repository.downloadedWork;
    if (session == null) return;
    try {
      if (await session.read('downloads', widget.task.id) == null) return;
      final library = DownloadLibrary(
        session: session,
        studentId: widget.task.studentId,
        isActive: () =>
            widget.repository.downloadedWork?.scope == session.scope,
      );
      await library.recordReceipt(widget.task.id, result);
    } catch (_) {
      if (mounted) {
        message(
          context,
          'Submission received, but the saved download could not be updated. Refresh it online before relying on its saved status.',
        );
      }
    }
  }

  Future<void> _clearAcceptedDraft() async {
    _closingDraft = true;
    try {
      await _work?.remove('quiz', widget.task.id);
    } catch (_) {
      /* Server receipt remains authoritative. */
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _persistQuiz();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> submit() async {
    if (_locked || busy || _loadingDraft) {
      return;
    }
    if (answers.contains(-1)) {
      message(context, 'Answer every question before submitting.');
      return;
    }
    setState(() => busy = true);
    try {
      await _persistQuiz();
      final box = outboxFor(widget.repository);
      if (box != null) {
        OutboxEntry queued;
        try {
          queued = await box.enqueue(widget.task, answers, submissionId);
        } catch (_) {
          if (mounted) {
            message(
              context,
              'Submission was not saved. Keep this quiz open, check device storage and retry saving. Your answers remain editable.',
            );
          }
          return;
        }
        if (!mounted) return;
        setState(() {
          _queued = true;
          answers.setAll(0, queued.answers);
          _draftStatus = 'Waiting to send · Answers locked';
        });
        unawaited(box.sync());
        return;
      }
      final result = await widget.repository.submit(
        widget.task,
        answers,
        submissionId,
      );
      await _cacheDownloadReceipt(result);
      await _clearAcceptedDraft();
      if (!mounted) {
        return;
      }
      await Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => ResultScreen(result: result)),
      );
      if (mounted) {
        Navigator.pop(context, true);
      }
    } on SubmissionPending {
      await _cacheDownloadReceipt(null);
      await _clearAcceptedDraft();
      if (!mounted) {
        return;
      }
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text('Answers saved'),
          content: const Text(
            'Awaiting grading. Your result will appear after your teacher opens or refreshes their workspace. Refresh your task list to check.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            ),
          ],
        ),
      );
      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (_) {
      if (mounted) {
        message(
          context,
          'Submission not confirmed. Check your connection and retry.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('Check your understanding')),
      body: _loadingDraft
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(_draftStatus),
                const SizedBox(height: 8),
                Text(
                  widget.readOnly
                      ? 'Submitted · Read only'
                      : 'You can return to the passage. Submit only when you are ready; grading requires a connection.',
                ),
                ...widget.task.material.questions.indexed.map(
                  (entry) => Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${entry.$1 + 1}. ${entry.$2.prompt}',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          ...entry.$2.options.indexed.map(
                            (o) => Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: answers[entry.$1] == o.$1
                                      ? Theme.of(
                                          context,
                                        ).colorScheme.secondaryContainer
                                      : null,
                                  alignment: Alignment.centerLeft,
                                  minimumSize: const Size(double.infinity, 48),
                                ),
                                onPressed: busy || _locked
                                    ? null
                                    : () {
                                        setState(() {
                                          answers[entry.$1] = o.$1;
                                          _revision++;
                                          _draftStatus = _work == null
                                              ? 'Saving is unavailable in this session.'
                                              : 'Saving answers…';
                                        });
                                        _persistQuiz();
                                      },
                                child: Text(
                                  '${answers[entry.$1] == o.$1 ? "✓ " : ""}${o.$2}',
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                if (!_locked)
                  FilledButton(
                    onPressed: busy ? null : submit,
                    child: Text(
                      busy ? 'Confirming submission…' : 'Submit answers',
                    ),
                  ),
              ],
            ),
    ),
  );
}

class ResultScreen extends StatelessWidget {
  const ResultScreen({super.key, required this.result, this.savedAt});
  final ReadingResult result;
  final DateTime? savedAt;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Your reading result')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        if (savedAt != null)
          Text('Saved ${savedTime(savedAt!)} · May be outdated.'),
        const Icon(Icons.task_alt, size: 56, color: Color(0xFF205B52)),
        const SizedBox(height: 16),
        Text(
          '${result.correct} / ${result.total}',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.displayMedium,
        ),
        const SizedBox(height: 24),
        ...result.skills.entries.map(
          (e) => ListTile(
            title: Text(e.key),
            trailing: Text('${e.value[0]}/${e.value[1]}'),
          ),
        ),
        const SizedBox(height: 16),
        Text('Let’s review', style: Theme.of(context).textTheme.titleLarge),
        ...result.feedback.indexed.map(
          (e) => ListTile(
            leading: CircleAvatar(child: Text('${e.$1 + 1}')),
            title: Text(e.$2),
          ),
        ),
      ],
    ),
  );
}

class MaterialDraftsScreen extends StatefulWidget {
  const MaterialDraftsScreen({super.key, required this.repository});
  final ReadingRepository repository;
  @override
  State<MaterialDraftsScreen> createState() => _MaterialDraftsScreenState();
}

class _MaterialDraftsScreenState extends State<MaterialDraftsScreen> {
  late final WorkSession? _work = widget.repository.localWork;
  List<SavedWork> _drafts = [];
  bool _loading = true;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final drafts = await _work?.list('material') ?? <SavedWork>[];
      if (mounted) {
        setState(() {
          _drafts = drafts;
          _loading = false;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Could not read saved drafts. Try again.';
        });
      }
    }
  }

  Future<void> _delete(SavedWork draft) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this draft?'),
        content: const Text(
          'This removes only the unpublished copy on this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep draft'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete draft'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    try {
      await _work?.remove('material', draft.id);
      await _load();
    } catch (_) {
      if (mounted) {
        message(context, 'Could not delete this draft. Try again.');
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Saved drafts')),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text(
                'Unpublished materials saved on this device. Only this account can open them.',
              ),
              const SizedBox(height: 16),
              if (_error != null) ...[
                Text(_error!),
                TextButton(onPressed: _load, child: const Text('Try again')),
              ] else if (_drafts.isEmpty)
                const Text(
                  'No drafts yet. Create a material and save your work.',
                ),
              ..._drafts.map(
                (d) => Card(
                  child: ListTile(
                    leading: const Icon(Icons.description_outlined),
                    title: Text(
                      (d.value['title'] as String? ?? '').trim().isEmpty
                          ? 'Untitled material'
                          : d.value['title'] as String,
                    ),
                    subtitle: Text(
                      'Saved ${calendarDate(d.updatedAt)} • Not published',
                    ),
                    trailing: IconButton(
                      tooltip: 'Delete draft',
                      onPressed: () => _delete(d),
                      icon: const Icon(Icons.delete_outline),
                    ),
                    onTap: () async {
                      await Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => MaterialEditor(
                            repository: widget.repository,
                            draftId: d.id,
                          ),
                        ),
                      );
                      await _load();
                    },
                  ),
                ),
              ),
            ],
          ),
  );
}

class MaterialEditor extends StatefulWidget {
  const MaterialEditor({super.key, required this.repository, this.draftId});
  final ReadingRepository repository;
  final String? draftId;
  @override
  State<MaterialEditor> createState() => _MaterialEditorState();
}

class _MaterialEditorState extends State<MaterialEditor>
    with WidgetsBindingObserver {
  final form = GlobalKey<FormState>();
  final title = TextEditingController(), passage = TextEditingController();
  final vocabulary = TextEditingController();
  String difficulty = readingDifficulties.first;
  final questions = <QuestionDraft>[QuestionDraft()];
  int grade = 7;
  bool busy = false;
  late final WorkSession? _work = widget.repository.localWork;
  late final String _draftId =
      widget.draftId ?? 'material-${DateTime.now().microsecondsSinceEpoch}';
  Timer? _draftTimer;
  bool _loadingMaterial = false,
      _restoringMaterial = false,
      _closedMaterial = false,
      _published = false,
      _dirty = false;
  int _draftRevision = 0;
  String _saveStatus = 'Drafts are saved on this device.';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    for (final c in [title, passage, vocabulary]) {
      c.addListener(_scheduleMaterial);
    }
    _watchQuestion(questions.first);
    if (widget.draftId != null) {
      _loadingMaterial = true;
      _restoreMaterial();
    }
    if (_work == null) {
      _saveStatus = 'Draft saving is unavailable in this session.';
    }
  }

  void _watchQuestion(QuestionDraft q) {
    for (final c in [q.prompt, q.explanation, ...q.options]) {
      c.addListener(_scheduleMaterial);
    }
  }

  Map<String, dynamic> _materialData() => {
    'title': title.text,
    'passage': passage.text,
    'vocabulary': vocabulary.text,
    'grade': grade,
    'difficulty': difficulty,
    'questions': questions
        .map(
          (q) => {
            'prompt': q.prompt.text,
            'options': q.options.map((c) => c.text).toList(),
            'skill': q.skill,
            'key': q.key,
            'explanation': q.explanation.text,
          },
        )
        .toList(),
  };
  Future<void> _restoreMaterial() async {
    try {
      final data = await _work?.read('material', _draftId);
      if (data == null) {
        throw const FormatException('Draft not found');
      }
      final restored = restoreMaterialDraft(data);
      if (!mounted) {
        return;
      }
      _restoringMaterial = true;
      title.text = data['title'] as String;
      passage.text = data['passage'] as String;
      vocabulary.text = data['vocabulary'] as String;
      grade = data['grade'] as int;
      difficulty = data['difficulty'] as String;
      for (final q in questions) {
        q.dispose();
      }
      questions.clear();
      for (final item in restored) {
        final q = QuestionDraft();
        q.prompt.text = item['prompt'] as String;
        q.explanation.text = item['explanation'] as String;
        q.skill = item['skill'] as String;
        q.key = item['key'] as int;
        for (var i = 0; i < 3; i++) {
          q.options[i].text = (item['options'] as List)[i] as String;
        }
        questions.add(q);
        _watchQuestion(q);
      }
      _restoringMaterial = false;
      setState(() {
        _loadingMaterial = false;
        _saveStatus = 'Saved draft restored. Not published yet.';
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loadingMaterial = false;
          _saveStatus =
              'Could not restore this draft. The stored copy has not been changed.';
        });
      }
      // Keep a failed record read-only; never overwrite a corrupt saved copy.
      _failedRestore = true;
    }
  }

  bool _failedRestore = false;
  void _scheduleMaterial() {
    if (_restoringMaterial ||
        _loadingMaterial ||
        _published ||
        _closedMaterial) {
      return;
    }
    _dirty = true;
    _draftRevision++;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 350), _persistMaterial);
  }

  Future<bool> _persistMaterial() async {
    _draftTimer?.cancel();
    if (!_dirty || _published || _loadingMaterial) {
      return true;
    }
    if (_work == null || _failedRestore) {
      return false;
    }
    final revision = _draftRevision;
    try {
      await _work.write('material', _draftId, _materialData());
      if (revision == _draftRevision) _dirty = false;
      if (mounted && !_closedMaterial) {
        setState(
          () => _saveStatus = 'Draft saved on this device. Not published yet.',
        );
      }
      return true;
    } catch (_) {
      if (mounted && !_closedMaterial) {
        setState(
          () => _saveStatus =
              'Could not save this draft. Keep the editor open and retry.',
        );
      }
      return false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _persistMaterial();
    }
  }

  @override
  void dispose() {
    _closedMaterial = true;
    _draftTimer?.cancel();
    _persistMaterial();
    WidgetsBinding.instance.removeObserver(this);
    title.dispose();
    passage.dispose();
    vocabulary.dispose();
    for (final q in questions) {
      q.dispose();
    }
    super.dispose();
  }

  String? requiredText(String? v) =>
      (v == null || v.trim().isEmpty) ? 'This field is required.' : null;
  Future<void> save() async {
    if (busy || !validateDraft()) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => busy = true);
    try {
      await _persistMaterial();
      await widget.repository.publish(
        title: title.text.trim(),
        passage: passage.text.trim(),
        grade: grade,
        difficulty: difficulty,
        vocabulary: vocabularyMap(),
        questions: questions
            .map(
              (q) => ReadingQuestion(
                q.prompt.text.trim(),
                q.options.map((c) => c.text.trim()).toList(),
                q.skill,
              ),
            )
            .toList(),
        keys: questions.map((q) => q.key).toList(),
        explanations: questions.map((q) => q.explanation.text.trim()).toList(),
      );
      _published = true;
      _draftTimer?.cancel();
      try {
        await _work?.remove('material', _draftId);
      } catch (_) {
        /* Published material remains available. */
      }
      if (mounted) {
        setState(() => busy = false);
        await WidgetsBinding.instance.endOfFrame;
        if (mounted) {
          Navigator.pop(context);
        }
      }
    } catch (_) {
      if (mounted) {
        message(
          context,
          'Could not publish. Check your connection and permissions.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  bool validateDraft() {
    String? problem;
    if (title.text.trim().isEmpty || title.text.length > 200) {
      problem = 'Enter a title (up to 200 characters).';
    } else if (passage.text.trim().isEmpty || passage.text.length > 20000) {
      problem = 'Enter a passage (up to 20,000 characters).';
    } else {
      problem = validateVocabulary(vocabulary.text);
      for (final entry in questions.indexed) {
        final q = entry.$2;
        if (q.prompt.text.trim().isEmpty ||
            q.prompt.text.length > 1000 ||
            q.options.any(
              (o) => o.text.trim().isEmpty || o.text.length > 500,
            ) ||
            q.explanation.text.trim().isEmpty ||
            q.explanation.text.length > 2000) {
          problem ??=
              'Complete question ${entry.$1 + 1}, all options, and its explanation.';
        }
      }
    }
    if (problem != null) {
      form.currentState?.validate();
      message(context, problem);
      return false;
    }
    form.currentState?.validate();
    return true;
  }

  String? validateVocabulary(String? value) {
    final lines = (value ?? '')
        .split('\n')
        .where((s) => s.trim().isNotEmpty)
        .toList();
    if (lines.length > 20) {
      return 'Use up to 20 vocabulary notes.';
    }
    final words = <String>{};
    for (final line in lines) {
      final split = line.indexOf('=');
      if (split < 1 ||
          line.substring(0, split).trim().isEmpty ||
          line.substring(split + 1).trim().isEmpty) {
        return 'Use word = meaning on each line.';
      }
      final word = line.substring(0, split).trim(),
          meaning = line.substring(split + 1).trim();
      if (word.length > 80 || meaning.length > 500) {
        return 'Use a word up to 80 characters and a meaning up to 500.';
      }
      if (!words.add(word.toLowerCase())) {
        return 'Use each vocabulary word only once.';
      }
    }
    return null;
  }

  Map<String, String> vocabularyMap() {
    final result = <String, String>{};
    for (final line
        in vocabulary.text.split('\n').where((s) => s.trim().isNotEmpty)) {
      final split = line.indexOf('=');
      result[line.substring(0, split).trim()] = line
          .substring(split + 1)
          .trim();
    }
    return result;
  }

  Future<void> preview() async {
    if (busy || !validateDraft()) {
      return;
    }
    FocusScope.of(context).unfocus();
    final material = ReadingMaterial(
      id: 'draft',
      title: title.text.trim(),
      passage: passage.text.trim(),
      grade: grade,
      difficulty: difficulty,
      vocabulary: vocabularyMap(),
      questions: questions
          .map(
            (q) => ReadingQuestion(
              q.prompt.text.trim(),
              q.options.map((o) => o.text.trim()).toList(),
              q.skill,
            ),
          )
          .toList(),
    );
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => MaterialPreviewScreen(
          material: material,
          keys: questions.map((q) => q.key).toList(),
          explanations: questions
              .map((q) => q.explanation.text.trim())
              .toList(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      PopScope(canPop: !busy, child: _buildEditor(context));

  Widget _buildEditor(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.draftId == null ? 'Create reading material' : 'Edit saved draft',
      ),
    ),
    body: _loadingMaterial
        ? const Center(child: CircularProgressIndicator())
        : AbsorbPointer(
            absorbing: busy || _failedRestore,
            child: Form(
              key: form,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(_saveStatus),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: busy || _failedRestore
                        ? null
                        : () async {
                            _dirty = true;
                            if (await _persistMaterial() && context.mounted) {
                              message(context, 'Draft saved on this device.');
                            }
                          },
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('Save draft'),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Published versions are fixed. Review your passage, answer keys, and explanations before publishing.',
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    key: const Key('material-title'),
                    controller: title,
                    validator: requiredText,
                    decoration: const InputDecoration(labelText: 'Title'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    initialValue: grade,
                    decoration: const InputDecoration(
                      labelText: 'Target grade',
                    ),
                    items: [7, 8, 9, 10]
                        .map(
                          (g) => DropdownMenuItem(
                            value: g,
                            child: Text('Grade $g'),
                          ),
                        )
                        .toList(),
                    onChanged: busy
                        ? null
                        : (g) {
                            setState(() => grade = g!);
                            _scheduleMaterial();
                          },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: difficulty,
                    decoration: const InputDecoration(
                      labelText: 'Practice difficulty',
                    ),
                    items: readingDifficulties
                        .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                        .toList(),
                    onChanged: busy
                        ? null
                        : (d) {
                            setState(() => difficulty = d!);
                            _scheduleMaterial();
                          },
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Difficulty is teacher-selected; it is not a validated reading level.',
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('material-passage'),
                    controller: passage,
                    minLines: 5,
                    maxLines: 12,
                    validator: requiredText,
                    decoration: const InputDecoration(labelText: 'Passage'),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('material-vocabulary'),
                    controller: vocabulary,
                    minLines: 2,
                    maxLines: 5,
                    validator: validateVocabulary,
                    decoration: const InputDecoration(
                      labelText: 'Vocabulary notes (optional)',
                      hintText:
                          'evidence = Information supporting a claim.\ncontext = Information surrounding an event.',
                      helperText:
                          'One word = meaning per line. Up to 20 words.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  ...questions.indexed.map((entry) {
                    final q = entry.$2;
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: [
                            Text('Question ${entry.$1 + 1}'),
                            const SizedBox(height: 12),
                            TextFormField(
                              key: ValueKey('question-${entry.$1}-prompt'),
                              controller: q.prompt,
                              validator: requiredText,
                              decoration: const InputDecoration(
                                labelText: 'Question',
                              ),
                            ),
                            const SizedBox(height: 12),
                            DropdownButtonFormField<String>(
                              initialValue: q.skill,
                              decoration: const InputDecoration(
                                labelText: 'Skill',
                              ),
                              items:
                                  [
                                        'Main idea',
                                        'Supporting details',
                                        'Inference',
                                        'Vocabulary',
                                      ]
                                      .map(
                                        (s) => DropdownMenuItem(
                                          value: s,
                                          child: Text(s),
                                        ),
                                      )
                                      .toList(),
                              onChanged: busy
                                  ? null
                                  : (s) {
                                      q.skill = s!;
                                      _scheduleMaterial();
                                    },
                            ),
                            ...q.options.indexed.map(
                              (o) => Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: TextFormField(
                                  key: ValueKey(
                                    'question-${entry.$1}-option-${o.$1}',
                                  ),
                                  controller: o.$2,
                                  validator: requiredText,
                                  decoration: InputDecoration(
                                    labelText: 'Option ${o.$1 + 1}',
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            DropdownButtonFormField<int>(
                              initialValue: q.key,
                              decoration: const InputDecoration(
                                labelText: 'Correct option',
                              ),
                              items: [0, 1, 2]
                                  .map(
                                    (i) => DropdownMenuItem(
                                      value: i,
                                      child: Text('Option ${i + 1}'),
                                    ),
                                  )
                                  .toList(),
                              onChanged: busy
                                  ? null
                                  : (i) {
                                      q.key = i!;
                                      _scheduleMaterial();
                                    },
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              key: ValueKey('question-${entry.$1}-explanation'),
                              controller: q.explanation,
                              validator: requiredText,
                              decoration: const InputDecoration(
                                labelText: 'Answer explanation',
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                  OutlinedButton(
                    onPressed: busy || questions.length >= 10
                        ? null
                        : () {
                            final q = QuestionDraft();
                            _watchQuestion(q);
                            setState(() => questions.add(q));
                            _scheduleMaterial();
                          },
                    child: const Text('Add question'),
                  ),
                  OutlinedButton.icon(
                    onPressed: busy ? null : preview,
                    icon: const Icon(Icons.preview_outlined),
                    label: const Text('Preview material'),
                  ),
                  FilledButton(
                    onPressed: busy ? null : save,
                    child: Text(busy ? 'Publishing…' : 'Publish material'),
                  ),
                ],
              ),
            ),
          ),
  );
}

class QuestionDraft {
  final prompt = TextEditingController(), explanation = TextEditingController();
  final options = List.generate(3, (_) => TextEditingController());
  String skill = 'Main idea';
  int key = 0;
  void dispose() {
    prompt.dispose();
    explanation.dispose();
    for (final c in options) {
      c.dispose();
    }
  }
}
