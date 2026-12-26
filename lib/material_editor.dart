import 'dart:async';
import 'package:flutter/material.dart';
import 'design.dart';
import 'domain.dart';
import 'practice.dart';
import 'quiz_generator.dart';
import 'core_widgets.dart';
import 'local_work.dart';
import 'work_models.dart';
import 'ui_details.dart';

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
      _replaceQuestions(restored);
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

  final _generator = QuizGenerator();
  String? _operation;
  int _count = 5;
  final _pending = <Map<String, dynamic>>[];
  (String, int, String, int)? _pendingSource;
  bool _cancelGeneration = false;

  Future<void> _generateQuestions(String story) async {
    final source = (story, grade, difficulty, _count);
    if (_pendingSource != source) {
      _pending.clear();
      _pendingSource = source;
    }
    _cancelGeneration = false;
    var retried = false;
    while (_pending.length < _count) {
      final remaining = _count - _pending.length;
      final previous = _pending.map((q) => q['prompt'] as String).toList();
      setState(() => _operation = 'Generated ${_pending.length} of $_count…');
      final List<Map<String, dynamic>> batch;
      try {
        batch = await _generator.generate(
          story,
          grade,
          difficulty,
          count: remaining > 5 ? 5 : remaining,
          previous: previous,
        );
      } on QuizRateLimit {
        if (!mounted || _cancelGeneration) return;
        if (retried) {
          throw const FormatException(
            'Groq limit reached. Tap Generate later to resume in this editor.',
          );
        }
        retried = true;
        for (var seconds = 60; seconds > 0; seconds--) {
          if (!mounted || _cancelGeneration) return;
          setState(() => _operation = 'Groq limit. Retrying in ${seconds}s…');
          await Future<void>.delayed(const Duration(seconds: 1));
        }
        if (!mounted || _cancelGeneration) return;
        continue;
      }
      retried = false;
      if (!mounted || _cancelGeneration) return;
      final seen = previous.map((s) => s.trim().toLowerCase()).toSet();
      for (final q in batch) {
        if (seen.add((q['prompt'] as String).trim().toLowerCase())) {
          _pending.add(q);
        }
      }
      if (_pending.length == previous.length) {
        throw const FormatException('Repeated questions. Try a longer story.');
      }
    }
    _replaceQuestions(_pending);
    _pending.clear();
    _scheduleMaterial();
    message(context, 'Generated $_count. Review and edit the questions below.');
  }

  void _replaceQuestions(List<Map<String, dynamic>> restored) {
    final previous = questions.toList();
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
    // Let mounted fields detach from their controllers before disposal.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final q in previous) {
        q.dispose();
      }
    });
  }

  Future<void> _useGenerator({required bool pdf}) async {
    if (busy) return;
    final story = passage.text.trim();
    if (!pdf && (story.isEmpty || story.length > 20000)) {
      message(context, 'Enter a passage of up to 20,000 characters.');
      return;
    }
    FocusScope.of(context).unfocus();
    final resume =
        !pdf &&
        _pending.isNotEmpty &&
        _pendingSource == (story, grade, difficulty, _count);
    final progress = resume ? ' Resume at ${_pending.length} of $_count.' : '';
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: Text(pdf ? 'Import a PDF?' : 'Generate $_count?'),
        content: Text(
          pdf
              ? 'The quiz server will extract text from your PDF. This replaces '
                    'the passage and clears existing questions on success. '
                    'Review the text before generating.'
              : 'Send the passage, grade and difficulty to Groq? '
                    'The new quiz replaces current questions only when ready. '
                    'Review each answer before publishing.$progress',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(pdf ? 'Choose PDF' : 'Generate'),
          ),
        ],
      ),
    );
    if (!mounted || approved != true || busy) return;
    setState(() {
      busy = true;
      _operation = pdf ? 'Reading PDF…' : 'Generating questions…';
    });
    try {
      if (pdf) {
        final text = await _generator.importPdf();
        if (!mounted || text == null) return;
        _pending.clear();
        passage.text = text;
        _replaceQuestions([]);
        questions.add(QuestionDraft());
        _watchQuestion(questions.first);
        message(context, 'Check the passage, then tap Generate questions.');
      } else {
        await _generateQuestions(story);
        return;
      }
      _scheduleMaterial();
    } on FormatException catch (error) {
      if (mounted && (pdf || !_cancelGeneration)) {
        message(context, error.message);
      }
    } catch (_) {
      if (mounted) {
        message(context, 'Check your connection and try again.');
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          _operation = null;
        });
      }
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
    bottomNavigationBar: busy && _operation != null
        ? SafeArea(
            child: ListTile(
              title: Text(_operation!),
              trailing: _operation == 'Reading PDF…'
                  ? null
                  : TextButton(
                      onPressed: () => setState(() {
                        _cancelGeneration = true;
                        _operation = 'Stopping…';
                      }),
                      child: const Text('Stop'),
                    ),
            ),
          )
        : null,
    body: _loadingMaterial
        ? const Center(child: CircularProgressIndicator())
        : AbsorbPointer(
            absorbing: busy || _failedRestore,
            child: Form(
              key: form,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  WorkNotice(child: Text(_saveStatus)),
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
                  if (!widget.repository.isDemo) ...[
                    OutlinedButton.icon(
                      onPressed: busy ? null : () => _useGenerator(pdf: true),
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                      label: const Text('Import PDF'),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      key: const Key('quiz-count'),
                      initialValue: _count,
                      decoration: const InputDecoration(
                        labelText: 'Number of questions (1–50)',
                      ),
                      menuMaxHeight: 320,
                      items: List.generate(
                        maxQuizQuestions,
                        (i) => DropdownMenuItem(
                          value: i + 1,
                          child: Text('${i + 1}'),
                        ),
                      ),
                      onChanged: busy
                          ? null
                          : (value) => setState(() => _count = value!),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: busy ? null : () => _useGenerator(pdf: false),
                      icon: const Icon(Icons.auto_awesome_outlined),
                      label: const Text('Generate questions'),
                    ),
                    if (_operation != null) const LinearProgressIndicator(),
                    const SizedBox(height: 12),
                  ],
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
                  const SizedBox(height: 24),
                  ...questions.indexed.map((entry) {
                    final q = entry.$2;
                    return Card(
                      key: ObjectKey(q),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                'Question ${entry.$1 + 1}',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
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
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: busy || questions.length >= maxQuizQuestions
                        ? null
                        : () {
                            final q = QuestionDraft();
                            _watchQuestion(q);
                            setState(() => questions.add(q));
                            _scheduleMaterial();
                          },
                    child: const Text('Add question'),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: busy ? null : preview,
                    icon: const Icon(Icons.preview_outlined),
                    label: const Text('Preview material'),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: busy ? null : save,
                    child: Text(
                      busy && _operation == null
                          ? 'Publishing…'
                          : 'Publish material',
                    ),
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
