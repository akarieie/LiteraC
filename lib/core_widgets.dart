import 'dart:async';
import 'package:flutter/material.dart';
import 'domain.dart';
import 'practice.dart';
import 'ui_details.dart';
import 'read_aloud_scope.dart';
import 'read_aloud_panel.dart';
import 'recording_review_screen.dart';

String practiceError(Object error) => error is StateError
    ? error.message
    : 'Could not save this change. Check your connection and try again.';

class MaterialPreviewScreen extends StatelessWidget {
  const MaterialPreviewScreen({
    super.key,
    required this.material,
    this.keys,
    this.explanations,
    this.onAssign,
  });
  final ReadingMaterial material;
  final List<int>? keys;
  final List<String>? explanations;
  final Future<void> Function()? onAssign;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Material preview')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(material.title, style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 8),
        Text(
          'Grade ${material.grade} • ${material.language} • ${material.difficulty}',
        ),
        const SizedBox(height: 20),
        Text(
          material.passage,
          style: const TextStyle(fontSize: 18, height: 1.6),
        ),
        if (material.vocabulary.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(
            'Vocabulary notes',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          ...material.vocabulary.entries.map(
            (e) => ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(e.key),
              subtitle: Text(e.value),
            ),
          ),
        ],
        const SizedBox(height: 20),
        Text(
          'Comprehension questions',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        ...material.questions.indexed.map(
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
                  Text('Skill: ${entry.$2.skill}'),
                  const SizedBox(height: 8),
                  ...entry.$2.options.indexed.map(
                    (o) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        '${keys != null && keys![entry.$1] == o.$1 ? "Correct: " : "${o.$1 + 1}. "}${o.$2}',
                      ),
                    ),
                  ),
                  if (explanations != null)
                    Text('Explanation: ${explanations![entry.$1]}'),
                ],
              ),
            ),
          ),
        ),
        if (onAssign != null) ...[
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: onAssign,
            icon: const Icon(Icons.send_outlined),
            label: const Text('Assign this material'),
          ),
        ],
      ],
    ),
  );
}

Future<bool> showAssignmentDialog(
  BuildContext context, {
  required ReadingRepository repository,
  required ReadingMaterial material,
  required List<ClassRoom> classes,
  String? studentId,
}) async {
  final available = classes
      .where((c) => studentId == null || c.students.contains(studentId))
      .toList();
  if (available.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Create a class and approve student enrollment first.'),
      ),
    );
    return false;
  }
  return await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => AssignmentDialog(
          repository: repository,
          material: material,
          classes: available,
          initialStudent: studentId,
        ),
      ) ??
      false;
}

class AssignmentDialog extends StatefulWidget {
  const AssignmentDialog({
    super.key,
    required this.repository,
    required this.material,
    required this.classes,
    this.initialStudent,
  });
  final ReadingRepository repository;
  final ReadingMaterial material;
  final List<ClassRoom> classes;
  final String? initialStudent;
  @override
  State<AssignmentDialog> createState() => _AssignmentDialogState();
}

class _AssignmentDialogState extends State<AssignmentDialog> {
  int classIndex = 0;
  late String? studentId = widget.initialStudent;
  DateTime? dueAt;
  bool busy = false, readAloud = false;
  String readAloudMode = 'assessed';
  String? error;
  Future<void> save() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.repository.assign(
        widget.material.id,
        widget.classes[classIndex].id,
        studentId: studentId,
        dueAt: dueAt,
        readAloudMode: readAloud ? readAloudMode : null,
      );
      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = practiceError(e);
        });
      }
    }
  }

  Future<void> chooseDate() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: dueAt ?? now.add(const Duration(days: 7)),
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 1, now.month, now.day),
    );
    if (date != null && mounted) {
      setState(
        () => dueAt = DateTime(date.year, date.month, date.day, 23, 59, 59),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.classes[classIndex];
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: const Text('Assign reading'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(widget.material.title),
                const SizedBox(height: 16),
                DropdownButtonFormField<int>(
                  initialValue: classIndex,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Class'),
                  items: widget.classes.indexed
                      .map(
                        (c) => DropdownMenuItem(
                          value: c.$1,
                          child: Text(
                            c.$2.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: busy
                      ? null
                      : (i) => setState(() {
                          classIndex = i!;
                          studentId = widget.initialStudent;
                        }),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  key: ValueKey(room.id),
                  initialValue: studentId ?? '*',
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Assign to'),
                  items: [
                    const DropdownMenuItem(
                      value: '*',
                      child: Text('Whole class'),
                    ),
                    ...room.students.map(
                      (id) => DropdownMenuItem(
                        value: id,
                        child: Text(
                          room.studentName(id),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                  onChanged: busy || widget.initialStudent != null
                      ? null
                      : (s) => setState(() => studentId = s == '*' ? null : s),
                ),
                const SizedBox(height: 12),
                Text(
                  studentId == null
                      ? '${room.students.length} enrolled students'
                      : 'One enrolled student',
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Read aloud'),
                  value: readAloud,
                  onChanged: busy
                      ? null
                      : (value) => setState(() => readAloud = value),
                ),
                if (readAloud) ...[
                  DropdownButtonFormField<String>(
                    initialValue: readAloudMode,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Recording mode',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'assessed',
                        child: Text('Assessed'),
                      ),
                      DropdownMenuItem(
                        value: 'practice',
                        child: Text('Practice'),
                      ),
                    ],
                    onChanged: busy
                        ? null
                        : (value) => setState(() => readAloudMode = value!),
                  ),
                  Text(
                    readAloudMode == 'assessed'
                        ? 'One take. You can allow another later.'
                        : 'Three practice takes. Offline starts are unverified.',
                  ),
                  const Text('Recording mode is fixed after assignment.'),
                ],
                TextButton.icon(
                  onPressed: busy ? null : chooseDate,
                  icon: const Icon(Icons.event_outlined),
                  label: Text(
                    dueAt == null
                        ? 'Add optional due date'
                        : 'Due ${calendarDate(dueAt!)}',
                  ),
                ),
                if (dueAt != null)
                  TextButton(
                    onPressed: busy ? null : () => setState(() => dueAt = null),
                    child: const Text('Remove due date'),
                  ),
                const Text(
                  'Due dates end at 11:59 PM on this device’s date. Overdue practice remains available. Materials are assigned once per student in a class.',
                ),
                if (room.students.isEmpty)
                  const Text('Approve at least one student before assigning.'),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: busy || room.students.isEmpty ? null : save,
            child: Text(busy ? 'Assigning…' : 'Assign reading'),
          ),
        ],
      ),
    );
  }
}

class CoreProgressPanel extends StatelessWidget {
  const CoreProgressPanel({super.key, required this.results});
  final List<ReadingResult> results;
  @override
  Widget build(BuildContext context) {
    if (results.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Text('Complete a reading activity to see results here.'),
        ),
      );
    }
    final evidence = practiceEvidence(results);
    final latest = evidence.latest;
    final history = results.where((r) => r.attemptNumber == 1).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DetailNotice(
          label: 'Practice scores only',
          details:
              'Activity scores describe these passages, not an official reading level or proof of learning gains.',
        ),
        const SizedBox(height: 16),
        if (latest != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Reading skills',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  Text(
                    '${evidence.history.length} passages · Grade ${latest.grade} · ${latest.difficulty}',
                  ),
                  const SizedBox(height: 12),
                  ...evidence.skills.entries.map(
                    (e) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${e.key} · ${e.value[1] == 0 ? 0 : (e.value[0] * 100 / e.value[1]).round()}%',
                          ),
                          const SizedBox(height: 4),
                          LinearProgressIndicator(
                            value: e.value[1] == 0
                                ? 0
                                : e.value[0] / e.value[1],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 16),
        Text('Score history', style: Theme.of(context).textTheme.titleLarge),
        ...history.map(
          (r) => Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.title, style: Theme.of(context).textTheme.titleMedium),
                  Text(
                    '${calendarDate(r.createdAt)} • Grade ${r.grade} • ${r.difficulty}',
                  ),
                  Text(
                    '${r.correct}/${r.total} correct • ${r.percentage.round()}%',
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(value: r.percentage / 100),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class StudentDetailScreen extends StatefulWidget {
  const StudentDetailScreen({
    super.key,
    required this.repository,
    required this.studentId,
    required this.name,
    required this.classes,
    required this.materials,
  });
  final ReadingRepository repository;
  final String studentId, name;
  final List<ClassRoom> classes;
  final List<ReadingMaterial> materials;
  @override
  State<StudentDetailScreen> createState() => _StudentDetailScreenState();
}

class _StudentDetailScreenState extends State<StudentDetailScreen> {
  void _audioChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    readAloudFor(widget.repository)?.removeListener(_audioChanged);
    super.dispose();
  }

  List<ReadingResult> results = [];
  List<ReadingTask> tasks = [];
  bool loading = true;
  String? error;
  int _refreshVersion = 0;
  Set<String> _audioUnknown = {};
  @override
  void initState() {
    super.initState();
    readAloudFor(widget.repository)?.addListener(_audioChanged);
    refresh();
  }

  Future<void> refresh() async {
    final version = ++_refreshVersion;
    final repository = widget.repository;
    final studentId = widget.studentId;
    bool current() =>
        mounted &&
        version == _refreshVersion &&
        identical(repository, widget.repository) &&
        studentId == widget.studentId;
    try {
      final r = await repository.results(), t = await repository.tasks();
      final audio = readAloudFor(repository);
      if (current()) {
        setState(() {
          results = r.where((r) => r.studentId == studentId).toList();
          tasks = t;
          _audioUnknown = t
              .where((task) => task.studentId == studentId)
              .map((task) => task.id)
              .toSet();
          loading = false;
          error = null;
        });
        unawaited(() async {
          for (final task in t.where((task) => task.studentId == studentId)) {
            if (!current() ||
                audio == null ||
                !audio.active ||
                !identical(readAloudFor(repository), audio)) {
              return;
            }
            if (audio.recording) continue;
            await audio.load(task);
            if (!current() ||
                !audio.active ||
                !identical(readAloudFor(repository), audio)) {
              return;
            }
            if (!audio.recording &&
                audio.available &&
                audio.snapshot(task.id).history != null &&
                audio.snapshot(task.id).errorCode == null) {
              setState(() => _audioUnknown.remove(task.id));
            }
          }
        }());
      }
    } catch (_) {
      if (current()) {
        setState(() {
          loading = false;
          error = 'Could not load student results. Try again.';
        });
      }
    }
  }

  Future<void> review(ReadingMaterial m) async {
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
              classes: widget.classes,
              studentId: widget.studentId,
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
  }

  @override
  Widget build(BuildContext context) {
    final suggestion = suggestPractice(
      studentId: widget.studentId,
      results: results,
      tasks: tasks,
      materials: widget.materials,
    );
    return Scaffold(
      appBar: AppBar(title: Text(widget.name)),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (widget.repository.isDemo)
                  const Text('DEMO • Sample activity results'),
                Text(
                  'Student progress',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                if (error != null) ...[
                  Text(error!),
                  TextButton(
                    onPressed: refresh,
                    child: const Text('Try again'),
                  ),
                ],
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Suggested next practice',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 8),
                        Text(suggestion.explanation),
                        const SizedBox(height: 8),
                        const Text(
                          'Rule-based practice support. A teacher must review the passage and decide; this does not diagnose a reading difficulty.',
                        ),
                        if (suggestion.material != null) ...[
                          const SizedBox(height: 12),
                          Text(suggestion.material!.title),
                          FilledButton(
                            onPressed: () => review(suggestion.material!),
                            child: const Text('Review suggested practice'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                CoreProgressPanel(results: results),
                const SizedBox(height: 20),
                Text(
                  'Recordings',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (_audioUnknown.isNotEmpty)
                  const Text('Recording status unknown or still checking.'),
                if (!tasks.any(
                      (t) =>
                          t.studentId == widget.studentId &&
                          (t.readAloudMode != null ||
                              readAloudFor(
                                    widget.repository,
                                  )?.snapshot(t.id).history?.legacyReceipt !=
                                  null),
                    ) &&
                    _audioUnknown.isEmpty)
                  const Text('No read-aloud activities assigned.'),
                for (final task in tasks.where(
                  (t) =>
                      t.studentId == widget.studentId &&
                      (t.readAloudMode != null ||
                          readAloudFor(
                                widget.repository,
                              )?.snapshot(t.id).history?.legacyReceipt !=
                              null),
                ))
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            task.material.title,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          if (readAloudFor(widget.repository)
                              case final audio?) ...[
                            if (_audioUnknown.contains(task.id))
                              const Text('Recording status unknown')
                            else ...[
                              Text(audioCompletion(audio.snapshot(task.id))),
                              Text(
                                audio
                                            .snapshot(task.id)
                                            .history
                                            ?.legacyReceipt !=
                                        null
                                    ? 'Legacy recording · Take count unavailable'
                                    : '${audioHistory(audio.snapshot(task.id)).length} takes',
                              ),
                              for (final take in audioHistory(
                                audio.snapshot(task.id),
                              ))
                                if (take.receipt != null)
                                  Text(
                                    'Take ${take.ordinal} · ${audioReceiptLabel(take.receipt!)}',
                                  ),
                            ],
                          ] else
                            const Text(
                              'Real recording is unavailable in this session.',
                            ),
                          TextButton(
                            onPressed: () async {
                              await Navigator.push<void>(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => RecordingReviewScreen(
                                    repository: widget.repository,
                                    task: task,
                                    studentName: widget.name,
                                  ),
                                ),
                              );
                              if (mounted) await refresh();
                            },
                            child: const Text('Open recording'),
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

class TextPromptDialog extends StatefulWidget {
  const TextPromptDialog({super.key, required this.title, required this.label});
  final String title, label;
  @override
  State<TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<TextPromptDialog> {
  final controller = TextEditingController();
  final form = GlobalKey<FormState>();
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void save() {
    if (form.currentState!.validate()) {
      Navigator.pop(context, controller.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: Form(
      key: form,
      child: TextFormField(
        controller: controller,
        maxLength: 200,
        autofocus: true,
        validator: (v) =>
            v == null || v.trim().isEmpty ? 'This field is required.' : null,
        textInputAction: TextInputAction.done,
        onFieldSubmitted: (_) => save(),
        decoration: InputDecoration(labelText: widget.label),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: save, child: const Text('Continue')),
    ],
  );
}
