import 'dart:async';
import 'package:flutter/material.dart';
import 'design.dart';
import 'domain.dart';
import 'practice.dart';
import 'local_work.dart';
import 'work_models.dart';
import 'downloads_screen.dart';
import 'offline_library.dart';
import 'outbox_scope.dart';
import 'submission_outbox.dart';
import 'ui_details.dart';

class ReadingScreen extends StatefulWidget {
  const ReadingScreen({
    super.key,
    required this.task,
    required this.repository,
    this.allowQuiz = true,
    this.offlineNotice,
  });
  final ReadingTask task;
  final ReadingRepository repository;
  final bool allowQuiz;
  final String? offlineNotice;
  @override
  State<ReadingScreen> createState() => _ReadingScreenState();
}

class _ReadingScreenState extends State<ReadingScreen>
    with WidgetsBindingObserver {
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
    }
  }

  @override
  void dispose() {
    _closing = true;
    _saveTimer?.cancel();
    _persistReading();
    WidgetsBinding.instance.removeObserver(this);
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.task.material;
    return Scaffold(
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
                ReadingLabel('Grade ${m.grade} · ${m.language}'),
                const SizedBox(height: 12),
                if (widget.task.dueAt != null)
                  Text('Due ${calendarDate(widget.task.dueAt!)}'),
                Text(
                  m.title,
                  style: Theme.of(context).textTheme.headlineMedium,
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
                Text(_workStatus, style: Theme.of(context).textTheme.bodySmall),
                const Divider(height: 32),
                const SizedBox(height: 12),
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
                if (!widget.allowQuiz)
                  const Text(
                    'This saved activity was already submitted. Refresh the download while online for the latest result.',
                  ),
                FilledButton(
                  onPressed: () async {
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
                      Navigator.pop(context);
                    }
                  },
                  child: Text(
                    widget.allowQuiz ? 'Start quiz' : 'Review questions',
                  ),
                ),
              ],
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
                WorkNotice(child: Text(_draftStatus)),
                const SizedBox(height: 8),
                Text(
                  widget.readOnly
                      ? 'Submitted · Read only'
                      : 'You can return to the passage. Submit only when you are ready; grading requires a connection.',
                ),
                const SizedBox(height: 16),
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
                                  disabledForegroundColor:
                                      answers[entry.$1] == o.$1
                                      ? ReadingColors.ink
                                      : ReadingColors.secondary,
                                  side: BorderSide(
                                    color: answers[entry.$1] == o.$1
                                        ? ReadingColors.amber
                                        : ReadingColors.line,
                                  ),
                                  backgroundColor: answers[entry.$1] == o.$1
                                      ? Theme.of(
                                          context,
                                        ).colorScheme.secondaryContainer
                                      : null,
                                  foregroundColor: answers[entry.$1] == o.$1
                                      ? Theme.of(
                                          context,
                                        ).colorScheme.onSecondaryContainer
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
                                child: Semantics(
                                  selected: answers[entry.$1] == o.$1,
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      ExcludeSemantics(
                                        child: Icon(
                                          answers[entry.$1] == o.$1
                                              ? Icons.check
                                              : Icons.radio_button_unchecked,
                                          size: 20,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(child: Text(o.$2)),
                                    ],
                                  ),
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
        ReadingLabel(result.title),
        const SizedBox(height: 24),
        const Icon(Icons.task_alt, size: 40, color: ReadingColors.amber),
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
            leading: SizedBox(
              width: 24,
              child: Text(
                '${e.$1 + 1}',
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
            title: Text(e.$2),
          ),
        ),
      ],
    ),
  );
}
