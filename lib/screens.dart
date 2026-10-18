import 'package:flutter/material.dart';
import 'domain.dart';

void message(BuildContext context, Object text) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$text')));
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.repository});
  final ReadingRepository repository;
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final email = TextEditingController(), password = TextEditingController();
  bool busy = false;
  String? error;
  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> login([String? role]) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final user = await widget.repository.signIn(
        role ?? email.text.trim(),
        password.text,
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => HomeScreen(repository: widget.repository, user: user),
        ),
      );
      await widget.repository.signOut();
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Sign-in failed. Check your account and connection.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(
                Icons.auto_stories_rounded,
                size: 64,
                color: Color(0xFF205B52),
              ),
              const SizedBox(height: 24),
              Text(
                'A little reading.\nA new possibility.',
                style: Theme.of(context).textTheme.headlineLarge,
              ),
              const SizedBox(height: 12),
              const Text('Reading Circle • Grades 7–10'),
              const SizedBox(height: 28),
              if (widget.repository.isDemo) ...[
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'DEMO • Sample data stays in memory and resets when the app restarts. Switch roles to try both experiences.',
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: busy ? null : () => login('student'),
                  icon: const Icon(Icons.school_outlined),
                  label: const Text('Explore as student'),
                ),
                OutlinedButton.icon(
                  onPressed: busy ? null : () => login('teacher'),
                  icon: const Icon(Icons.dashboard_outlined),
                  label: const Text('Explore as teacher'),
                ),
              ] else ...[
                TextField(
                  controller: email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Email'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: password,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Password'),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: busy ? null : login,
                  child: const Text('Sign in'),
                ),
                const Text(
                  'Use the account provided by your school. Contact your teacher for account assistance.',
                ),
              ],
              if (busy) const LinearProgressIndicator(),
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
    ),
  );
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.repository, required this.user});
  final ReadingRepository repository;
  final ReaderUser user;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int tab = 0;
  bool loading = true;
  String? error;
  List<ReadingTask> tasks = [];
  List<ReadingResult> results = [];
  List<ReadingMaterial> materials = [];
  List<ClassRoom> classes = [];
  List<Map<String, String>> requests = [];
  bool get teacher => widget.user.role == UserRole.teacher;
  @override
  void initState() {
    super.initState();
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
      if (!mounted) return;
      setState(() {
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
      if (mounted) await refresh();
    } catch (e) {
      if (mounted) message(context, e);
    }
  }

  Future<String?> ask(String title, String label) async {
    final c = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          decoration: InputDecoration(labelText: label),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (c.text.trim().isNotEmpty) Navigator.pop(ctx, c.text.trim());
            },
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    // Dispose after the dialog transition has released its text field.
    Future<void>.delayed(const Duration(seconds: 1), c.dispose);
    return value;
  }

  bool completed(ReadingTask t) =>
      results.any((r) => r.assignmentId == t.id && r.studentId == t.studentId);
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(teacher ? 'Teacher workspace' : 'Reading Circle'),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: loading ? null : refresh,
          icon: const Icon(Icons.refresh),
        ),
        IconButton(
          tooltip: 'Sign out',
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.logout),
        ),
      ],
    ),
    body: Column(
      children: [
        if (widget.repository.isDemo)
          const Material(
            color: Color(0xFFFFE8AC),
            child: SizedBox(
              width: double.infinity,
              child: Padding(
                padding: EdgeInsets.all(8),
                child: Text(
                  'DEMO • Sample data • No student records are uploaded',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
        Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(error!),
                      TextButton(
                        onPressed: refresh,
                        child: const Text('Try again'),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: refresh,
                  child: ListView(
                    padding: const EdgeInsets.all(20),
                    children: content(),
                  ),
                ),
        ),
      ],
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: tab,
      onDestinationSelected: (i) => setState(() => tab = i),
      destinations: teacher
          ? const [
              NavigationDestination(
                icon: Icon(Icons.dashboard_outlined),
                label: 'Overview',
              ),
              NavigationDestination(
                icon: Icon(Icons.library_books_outlined),
                label: 'Materials',
              ),
              NavigationDestination(
                icon: Icon(Icons.groups_outlined),
                label: 'Classes',
              ),
              NavigationDestination(
                icon: Icon(Icons.insights),
                label: 'Students',
              ),
            ]
          : const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                label: 'Home',
              ),
              NavigationDestination(
                icon: Icon(Icons.menu_book),
                label: 'Reading',
              ),
              NavigationDestination(
                icon: Icon(Icons.insights),
                label: 'Progress',
              ),
            ],
    ),
  );
  Widget heading(String title, String subtitle) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        Text(subtitle),
      ],
    ),
  );
  Widget stat(String title, String value) => Card(
    child: ListTile(
      title: Text(title),
      trailing: Text(value, style: Theme.of(context).textTheme.titleLarge),
    ),
  );
  List<Widget> content() {
    if (teacher) return teacherContent();
    if (tab == 2) {
      return [
        heading(
          'Your reading journey',
          'First attempts are shown separately from practice completion.',
        ),
        ...progress(results),
      ];
    }
    return [
      heading(
        tab == 0 ? 'Hello, ${widget.user.name}.' : 'Your reading tasks',
        'Read at your own pace. Think about what the passage is telling you.',
      ),
      if (tab == 0) ...[
        stat('Activities completed', '${results.length}'),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () async {
            final code = await ask('Join a class', 'Class code');
            if (code != null) {
              await action(() async {
                await widget.repository.requestJoin(code);
                if (mounted) {
                  message(
                    context,
                    'Request sent. Your teacher must approve it.',
                  );
                }
              });
            }
          },
          icon: const Icon(Icons.group_add_outlined),
          label: const Text('Join a class'),
        ),
        const SizedBox(height: 20),
      ],
      if (tasks.isEmpty)
        const Text(
          'No reading tasks yet. Ask your teacher to assign a passage.',
        ),
      ...tasks.map(
        (t) => Card(
          child: ListTile(
            leading: Icon(
              completed(t)
                  ? Icons.check_circle_outline
                  : Icons.auto_stories_outlined,
            ),
            title: Text(t.material.title),
            subtitle: Text(
              'Grade ${t.material.grade} • ${completed(t) ? "Completed" : "Ready to read"}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              if (completed(t)) {
                final r = results.firstWhere((r) => r.assignmentId == t.id);
                await Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => ResultScreen(result: r),
                  ),
                );
              } else {
                await Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        ReadingScreen(task: t, repository: widget.repository),
                  ),
                );
              }
              if (mounted) await refresh();
            },
          ),
        ),
      ),
    ];
  }

  List<Widget> progress(List<ReadingResult> data) {
    if (data.isEmpty) {
      return [
        const Card(
          child: Padding(
            padding: EdgeInsets.all(20),
            child: Text('Complete a reading activity to see results here.'),
          ),
        ),
      ];
    }
    final first = data.where((r) => r.attemptNumber == 1).toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return [
      const Text(
        'Quiz results describe performance on these activities, not an official reading level.',
      ),
      const SizedBox(height: 12),
      ...first.map(
        (r) => Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.title, style: Theme.of(context).textTheme.titleMedium),
                Text(
                  '${r.createdAt.toLocal().toString().substring(0, 10)} • ${r.correct}/${r.total} correct • ${r.percentage.round()}%',
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(value: r.percentage / 100),
                const SizedBox(height: 10),
                ...r.skills.entries.map(
                  (s) => Text('${s.key}: ${s.value[0]}/${s.value[1]} correct'),
                ),
              ],
            ),
          ),
        ),
      ),
    ];
  }

  List<Widget> teacherContent() {
    if (tab == 1) {
      return [
        heading(
          'Reading materials',
          'Original sample passage included. Review every material before assigning it.',
        ),
        FilledButton.icon(
          onPressed: () async {
            await Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => MaterialEditor(repository: widget.repository),
              ),
            );
            if (mounted) await refresh();
          },
          icon: const Icon(Icons.add),
          label: const Text('Create material'),
        ),
        const SizedBox(height: 12),
        ...materials.map(
          (m) => Card(
            child: ListTile(
              title: Text(m.title),
              subtitle: Text('Grade ${m.grade} • ${m.difficulty}'),
              trailing: const Icon(Icons.send_outlined),
              onTap: () async {
                if (classes.isEmpty) {
                  message(context, 'Create a class first.');
                  return;
                }
                final id = await showDialog<String>(
                  context: context,
                  builder: (ctx) => SimpleDialog(
                    title: const Text('Assign to a class'),
                    children: classes
                        .map(
                          (c) => SimpleDialogOption(
                            onPressed: () => Navigator.pop(ctx, c.id),
                            child: Text(c.name),
                          ),
                        )
                        .toList(),
                  ),
                );
                if (id != null) {
                  await action(() => widget.repository.assign(m.id, id));
                }
              },
            ),
          ),
        ),
      ];
    }
    if (tab == 2) {
      return [
        heading(
          'Your classes',
          'Students request to join; you decide who belongs to your class.',
        ),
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
        ...classes.map(
          (c) => Card(
            child: ListTile(
              title: Text(c.name),
              subtitle: SelectableText(
                'Code: ${c.code}\n${c.students.length} students',
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        const Text('Pending join requests'),
        ...requests.map(
          (r) => Card(
            child: ListTile(
              title: Text(r['name'] ?? r['studentId']!),
              subtitle: Text(r['classId']!),
              trailing: TextButton(
                onPressed: () => action(
                  () => widget.repository.approveJoin(
                    r['classId']!,
                    r['studentId']!,
                  ),
                ),
                child: const Text('Approve'),
              ),
            ),
          ),
        ),
        if (requests.isEmpty) const Text('No requests waiting.'),
      ];
    }
    if (tab == 3) {
      final ids = {
        ...classes.expand((c) => c.students),
        ...results.map((r) => r.studentId),
      };
      return [
        heading(
          'Student progress',
          'Review individual activities and choose the next practice material.',
        ),
        if (ids.isEmpty) const Text('Your enrolled students will appear here.'),
        ...ids.map(
          (id) => Card(
            child: ListTile(
              title: Text(id),
              subtitle: Text(
                '${results.where((r) => r.studentId == id).length} activities completed',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                final history = results
                    .where((r) => r.studentId == id)
                    .toList();
                Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: const Text('Student progress')),
                      body: ListView(
                        padding: const EdgeInsets.all(20),
                        children: [
                          Text('Student: $id'),
                          const SizedBox(height: 16),
                          const Card(
                            child: Padding(
                              padding: EdgeInsets.all(16),
                              child: Text(
                                'Suggestions require at least five answers for a skill within the latest three first attempts in the same language and difficulty. Teacher review is required. Automatic suggestions are a later milestone.',
                              ),
                            ),
                          ),
                          ...progress(history),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ];
    }
    return [
      heading(
        'Small steps, visible progress.',
        'Your class reading activity at a glance.',
      ),
      stat('Classes', '${classes.length}'),
      stat('Assignments', '${tasks.length}'),
      stat('Submissions', '${results.length}'),
      const SizedBox(height: 20),
      const Card(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Text(
            'Start with one passage. Assign it from Materials, then review results in Students. In demo mode, sign out and switch to the student role to complete the activity.',
          ),
        ),
      ),
    ];
  }
}

class ReadingScreen extends StatefulWidget {
  const ReadingScreen({
    super.key,
    required this.task,
    required this.repository,
  });
  final ReadingTask task;
  final ReadingRepository repository;
  @override
  State<ReadingScreen> createState() => _ReadingScreenState();
}

class _ReadingScreenState extends State<ReadingScreen> {
  double size = 18;
  @override
  Widget build(BuildContext context) {
    final m = widget.task.material;
    return Scaffold(
      appBar: AppBar(title: const Text('Time to read')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            'GRADE ${m.grade} • READING PRACTICE',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 12),
          Text(m.title, style: Theme.of(context).textTheme.headlineMedium),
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
                  onChanged: (v) => setState(() => size = v),
                ),
              ),
            ],
          ),
          Text(m.passage, style: TextStyle(fontSize: size, height: 1.7)),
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
          FilledButton(
            onPressed: () async {
              final done = await Navigator.push<bool>(
                context,
                MaterialPageRoute(
                  builder: (_) => QuizScreen(
                    task: widget.task,
                    repository: widget.repository,
                  ),
                ),
              );
              if (done == true && context.mounted) Navigator.pop(context);
            },
            child: const Text('Check my understanding'),
          ),
        ],
      ),
    );
  }
}

class QuizScreen extends StatefulWidget {
  const QuizScreen({super.key, required this.task, required this.repository});
  final ReadingTask task;
  final ReadingRepository repository;
  @override
  State<QuizScreen> createState() => _QuizScreenState();
}

class _QuizScreenState extends State<QuizScreen> {
  late final List<int> answers;
  late final String submissionId;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    answers = List.filled(widget.task.material.questions.length, -1);
    submissionId = '${widget.task.id}-${DateTime.now().microsecondsSinceEpoch}';
  }

  Future<void> submit() async {
    if (answers.contains(-1)) {
      message(context, 'Answer every question before submitting.');
      return;
    }
    setState(() => busy = true);
    try {
      final result = await widget.repository.submit(
        widget.task,
        answers,
        submissionId,
      );
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => ResultScreen(result: result)),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        message(
          context,
          'Submission not confirmed. Check your connection and retry.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('Check your understanding')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'You can return to the passage before submitting. Answers on this screen are not saved if you leave it.',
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
                          onPressed: busy
                              ? null
                              : () => setState(() => answers[entry.$1] = o.$1),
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
          FilledButton(
            onPressed: busy ? null : submit,
            child: Text(busy ? 'Confirming submission…' : 'Submit answers'),
          ),
        ],
      ),
    ),
  );
}

class ResultScreen extends StatelessWidget {
  const ResultScreen({super.key, required this.result});
  final ReadingResult result;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Your reading result')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Icon(Icons.task_alt, size: 56, color: Color(0xFF205B52)),
        const SizedBox(height: 16),
        Text(
          '${result.correct} / ${result.total}',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.displayMedium,
        ),
        const Text(
          'Keep learning, one passage at a time.',
          textAlign: TextAlign.center,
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

class MaterialEditor extends StatefulWidget {
  const MaterialEditor({super.key, required this.repository});
  final ReadingRepository repository;
  @override
  State<MaterialEditor> createState() => _MaterialEditorState();
}

class _MaterialEditorState extends State<MaterialEditor> {
  final form = GlobalKey<FormState>();
  final title = TextEditingController(), passage = TextEditingController();
  final questions = <QuestionDraft>[QuestionDraft()];
  int grade = 7;
  bool busy = false;
  @override
  void dispose() {
    title.dispose();
    passage.dispose();
    for (final q in questions) {
      q.dispose();
    }
    super.dispose();
  }

  String? requiredText(String? v) =>
      (v == null || v.trim().isEmpty) ? 'This field is required.' : null;
  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      await widget.repository.publish(
        title: title.text.trim(),
        passage: passage.text.trim(),
        grade: grade,
        difficulty: 'Teacher-selected: introductory',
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
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        message(
          context,
          'Could not publish. Check your connection and permissions.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Create reading material')),
    body: Form(
      key: form,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Published versions are fixed. Review your passage, answer keys, and explanations before publishing.',
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: title,
            validator: requiredText,
            decoration: const InputDecoration(labelText: 'Title'),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: grade,
            decoration: const InputDecoration(labelText: 'Target grade'),
            items: [7, 8, 9, 10]
                .map((g) => DropdownMenuItem(value: g, child: Text('Grade $g')))
                .toList(),
            onChanged: busy ? null : (g) => setState(() => grade = g!),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: passage,
            minLines: 5,
            maxLines: 12,
            validator: requiredText,
            decoration: const InputDecoration(labelText: 'Passage'),
          ),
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
                      controller: q.prompt,
                      validator: requiredText,
                      decoration: const InputDecoration(labelText: 'Question'),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: q.skill,
                      decoration: const InputDecoration(labelText: 'Skill'),
                      items:
                          [
                                'Main idea',
                                'Supporting details',
                                'Inference',
                                'Vocabulary',
                              ]
                              .map(
                                (s) =>
                                    DropdownMenuItem(value: s, child: Text(s)),
                              )
                              .toList(),
                      onChanged: busy ? null : (s) => q.skill = s!,
                    ),
                    ...q.options.indexed.map(
                      (o) => Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: TextFormField(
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
                      onChanged: busy ? null : (i) => q.key = i!,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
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
                : () => setState(() => questions.add(QuestionDraft())),
            child: const Text('Add question'),
          ),
          FilledButton(
            onPressed: busy ? null : save,
            child: Text(busy ? 'Publishing…' : 'Publish material'),
          ),
        ],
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
