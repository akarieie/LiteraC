import 'package:flutter/material.dart';
import 'design.dart';
import 'domain.dart';
import 'practice.dart';
import 'ui_details.dart';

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
        ReadingLabel(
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
              padding: const EdgeInsets.all(20),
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
  bool busy = false;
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
              padding: const EdgeInsets.all(20),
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
                      padding: const EdgeInsets.only(bottom: 12),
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
              padding: const EdgeInsets.all(20),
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
  List<ReadingResult> results = [];
  List<ReadingTask> tasks = [];
  bool loading = true;
  String? error;
  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    try {
      final r = await widget.repository.results(),
          t = await widget.repository.tasks();
      if (mounted) {
        setState(() {
          results = r.where((r) => r.studentId == widget.studentId).toList();
          tasks = t;
          loading = false;
          error = null;
        });
      }
    } catch (_) {
      if (mounted) {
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
                  const Text('Demo · Sample activity results'),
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
                    padding: const EdgeInsets.all(20),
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
