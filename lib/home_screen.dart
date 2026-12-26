import 'dart:async';
import 'package:flutter/material.dart';
import 'design.dart';
import 'domain.dart';
import 'practice.dart';
import 'core_widgets.dart';
import 'account_screen.dart';
import 'assignment_tracking_screen.dart';
import 'local_work.dart';
import 'work_models.dart';
import 'downloads_screen.dart';
import 'outbox_scope.dart';
import 'saved_work_screen.dart';
import 'ui_details.dart';
import 'submission_outbox.dart';
import 'screens.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.repository, required this.user});
  final ReadingRepository repository;
  final ReaderUser user;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  SubmissionOutbox? _outbox;
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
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
    refresh();
  }

  Future<void> refresh() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final t = await widget.repository.tasks();
      final r = await widget.repository.results();
      final m = teacher
          ? await widget.repository.materials()
          : <ReadingMaterial>[];
      final c = teacher ? await widget.repository.classes() : <ClassRoom>[];
      final j = teacher
          ? await widget.repository.joinRequests()
          : <Map<String, String>>[];
      final started = <String>{};
      if (!teacher) {
        try {
          final session = widget.repository.localWork;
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
      if (!mounted) {
        return;
      }
      setState(() {
        _startedTasks = started;
        tasks = t;
        results = r;
        materials = m;
        classes = c;
        requests = j;
        loading = false;
      });
    } catch (_) {
      if (mounted) {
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
    final status = taskStatus(task, results, DateTime.now());
    return status == 'To do' && _startedTasks.contains(task.id)
        ? 'In progress'
        : status;
  }

  bool completed(ReadingTask t) =>
      results.any((r) => r.assignmentId == t.id && r.studentId == t.studentId);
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
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'LiteraC',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                  ),
                  Text(
                    teacher ? 'Teacher' : 'Student',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: ReadingColors.muted,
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
                color: ReadingColors.raised,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: const Text(
                  'Demo Â· Sample data',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: ReadingColors.secondary,
                  ),
                ),
              ),
            if (widget.repository.offlineProfileVerifiedAt != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: DetailNotice(
                  label:
                      'Offline Â· Verified ${savedTime(widget.repository.offlineProfileVerifiedAt!)}',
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
                              color: ReadingColors.muted,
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
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: ReadingColors.surface,
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: ReadingColors.line),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x1F352B23),
                  blurRadius: 20,
                  offset: Offset(0, 6),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: NavigationBar(
                height: 80,
                indicatorShape: const StadiumBorder(),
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
          ),
        ),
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
        'Reading practice',
        style: Theme.of(context).textTheme.headlineMedium,
      ),
      const SizedBox(height: 8),
      Text(
        'For ${user.name}',
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: ReadingColors.secondary),
      ),
      const SizedBox(height: 24),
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
                  SizedBox(width: 8),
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
    if (completed(task)) {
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
          'Grade ${task.material.grade} Â· ${_status(task)}${task.dueAt == null ? '' : ' Â· Due ${calendarDate(task.dueAt!)}'}';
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
          color: ReadingColors.surface,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ReadingLabel(meta),
                const SizedBox(height: 12),
                Text(
                  task.material.title,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton(
                          onPressed: () => _openTask(task),
                          child: Text(
                            completed(task)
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
            vertical: 12,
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
    final trackAssignments = await showModalBottomSheet<bool>(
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
            Text(
              '${room.students.length} ${room.students.length == 1 ? 'student' : 'students'}',
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    _assignClass(room);
                  },
                  icon: const Icon(Icons.add),
                  label: const Text('Assign reading'),
                ),
                OutlinedButton.icon(
                  onPressed: () => Navigator.pop(sheetContext, true),
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('Assignment tracking'),
                ),
              ],
            ),
            const SizedBox(height: 24),
            Text('Class code', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            SelectableText(room.code),
            const SizedBox(height: 24),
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
    if (trackAssignments != true || !mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            AssignmentTrackingScreen(room: room, repository: widget.repository),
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
              subtitle: Text('Grade ${m.grade} Â· ${m.difficulty}'),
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
                horizontal: 20,
                vertical: 12,
              ),
              leading: const Icon(Icons.groups_outlined),
              title: Text(room.name),
              subtitle: Text(
                '${room.students.length} ${room.students.length == 1 ? 'student' : 'students'}${requests.any((r) => r['classId'] == room.id) ? ' Â· Join requests' : ''}',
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
