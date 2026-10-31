import 'domain.dart';
import 'auth.dart';
import 'local_work.dart';
import 'offline_models.dart';

class DemoRepository implements ReadingRepository {
  ReaderUser? _user;
  final _names = <String, String>{
    'teacher-demo': 'Teacher',
    'student-demo': 'Alex',
  };
  final _classes = <ClassRoom>[];
  final _tasks = <ReadingTask>[];
  final _results = <ReadingResult>[];
  final _requests = <Map<String, String>>[];
  final _materials = <ReadingMaterial>[];
  final _keys = <String, List<int>>{};
  final _explanations = <String, List<String>>{};
  final _submissions = <String, ReadingResult>{};
  int _sequence = 0;
  final WorkStore _work;
  final WorkStore _downloads;
  DemoRepository({WorkStore? workStore, WorkStore? downloadStore})
    : _work = workStore ?? MemoryWorkStore(),
      _downloads = downloadStore ?? MemoryWorkStore() {
    _classes.add(
      const ClassRoom(
        'class-demo',
        'Grade 7 • Reading circle',
        'READ710',
        ['student-demo'],
        studentNames: {'student-demo': 'Alex'},
      ),
    );
    _seed();
    _tasks.add(
      ReadingTask(
        'task-demo',
        _materials.first,
        'student-demo',
        classId: 'class-demo',
      ),
    );
    _addPracticeSamples();
  }
  @override
  bool get isDemo => true;
  @override
  WorkSession? get localWork =>
      _user == null ? null : _work.forAccount('demo:${_user!.id}');
  @override
  WorkSession? get downloadedWork => _user == null
      ? null
      : _downloads.forAccount(offlineScope('demo', _user!.id));
  @override
  DateTime? get offlineProfileVerifiedAt => null;
  @override
  Future<OfflineDownload> fetchDownload(String assignmentId) async {
    final user = _user;
    if (user == null || user.role != UserRole.student) {
      throw const AuthenticationFailure('invalid-credential');
    }
    final task = _tasks
        .where((t) => t.id == assignmentId && t.studentId == user.id)
        .firstOrNull;
    if (task == null) throw StateError('Activity not found.');
    final result = _results
        .where((r) => r.assignmentId == task.id && r.studentId == user.id)
        .firstOrNull;
    return OfflineDownload(
      task: ReadingTask(
        task.id,
        task.material,
        task.studentId,
        classId: task.classId,
        submitted:
            task.submitted ||
            result != null ||
            _submissions.containsKey(task.id),
        dueAt: task.dueAt,
        readAloudMode: task.readAloudMode,
      ),
      result: result,
      savedAt: DateTime.now(),
    );
  }

  @override
  Future<ReaderUser?> currentUser() async => _user;
  @override
  Future<ReaderUser> signIn(String email, String password) async {
    final address = email.trim().toLowerCase();
    if (password != DemoAccounts.password ||
        ![
          DemoAccounts.studentEmail,
          DemoAccounts.teacherEmail,
        ].contains(address)) {
      throw const AuthenticationFailure('invalid-credential');
    }
    _user = address == DemoAccounts.teacherEmail
        ? ReaderUser(
            'teacher-demo',
            _names['teacher-demo']!,
            UserRole.teacher,
            email: DemoAccounts.teacherEmail,
          )
        : ReaderUser(
            'student-demo',
            _names['student-demo']!,
            UserRole.student,
            email: DemoAccounts.studentEmail,
          );
    return _user!;
  }

  @override
  Future<ReaderUser> signUp(
    String name,
    String email,
    String password,
    UserRole role,
  ) async {
    throw const AuthenticationFailure('registration-demo');
  }

  @override
  Future<ReaderUser> completeProfile(String name, UserRole role) async {
    throw const AuthenticationFailure('registration-demo');
  }

  @override
  Future<ReaderUser> updateDisplayName(String name) async {
    if (validateDisplayName(name) != null) {
      throw const AuthenticationFailure('invalid-registration');
    }
    if (_user == null) {
      throw const AuthenticationFailure('invalid-credential');
    }
    _names[_user!.id] = name.trim();
    return _user = ReaderUser(
      _user!.id,
      name.trim(),
      _user!.role,
      email: _user!.email,
    );
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    throw const AuthenticationFailure('demo-mode');
  }

  @override
  Future<void> signOut() async {
    _user = null;
  }

  @override
  Future<List<ReadingMaterial>> materials() async => List.of(_materials);
  @override
  Future<List<ReadingTask>> tasks() async => _user?.role == UserRole.teacher
      ? List.of(_tasks)
      : _tasks.where((t) => t.studentId == _user?.id).toList();
  @override
  Future<List<ReadingResult>> results() async => _user?.role == UserRole.teacher
      ? List.of(_results)
      : _results.where((r) => r.studentId == _user?.id).toList();
  @override
  Future<List<ClassRoom>> classes() async => List.of(_classes);
  @override
  Future<void> requestJoin(String code) async {
    final room = _classes
        .where((c) => c.code == code.trim().toUpperCase())
        .firstOrNull;
    if (room == null) {
      throw StateError('Class code not found.');
    }
    if (room.students.contains(_user!.id)) {
      throw StateError('You already belong to this class.');
    }
    if (!_requests.any(
      (r) => r['classId'] == room.id && r['studentId'] == _user!.id,
    )) {
      _requests.add({
        'classId': room.id,
        'studentId': _user!.id,
        'name': _user!.name,
      });
    }
  }

  @override
  Future<List<Map<String, String>>> joinRequests() async => List.of(_requests);
  @override
  Future<void> approveJoin(String classId, String studentId) async {
    final i = _classes.indexWhere((c) => c.id == classId);
    final c = _classes[i];
    _classes[i] = ClassRoom(
      c.id,
      c.name,
      c.code,
      {...c.students, studentId}.toList(),
      studentNames: {
        ...c.studentNames,
        studentId: _requests.firstWhere(
          (r) => r['classId'] == classId && r['studentId'] == studentId,
        )['name']!,
      },
    );
    _requests.removeWhere(
      (r) => r['classId'] == classId && r['studentId'] == studentId,
    );
  }

  @override
  Future<void> createClass(String name) async {
    _sequence++;
    _classes.add(
      ClassRoom('class-$_sequence', name, 'READ${100 + _sequence}', []),
    );
  }

  @override
  Future<void> assign(
    String materialId,
    String classId, {
    String? studentId,
    DateTime? dueAt,
    String? readAloudMode,
  }) async {
    if (readAloudMode != null &&
        !['practice', 'assessed'].contains(readAloudMode)) {
      throw ArgumentError.value(readAloudMode, 'readAloudMode');
    }
    if (_user?.role != UserRole.teacher) {
      throw StateError('Teacher access required.');
    }
    final m = _materials.firstWhere((m) => m.id == materialId);
    final c = _classes.firstWhere((c) => c.id == classId);
    final recipients = studentId == null ? c.students : [studentId];
    if (recipients.isEmpty || recipients.any((s) => !c.students.contains(s))) {
      throw StateError('Choose enrolled students.');
    }
    if (dueAt != null &&
        (!dueAt.isAfter(DateTime.now()) ||
            dueAt.isAfter(DateTime.now().add(const Duration(days: 366))))) {
      throw StateError('Choose a future due date.');
    }
    var added = 0;
    for (final student in recipients) {
      if (_tasks.any(
        (t) =>
            t.classId == classId &&
            t.studentId == student &&
            t.material.id == materialId,
      )) {
        continue;
      }
      _tasks.add(
        ReadingTask(
          'task-${++_sequence}',
          m,
          student,
          classId: classId,
          dueAt: dueAt,
          readAloudMode: readAloudMode,
        ),
      );
      added++;
    }
    if (added == 0) {
      throw StateError(
        'This material is already assigned to the selected students.',
      );
    }
  }

  @override
  Future<ReadingResult> submit(
    ReadingTask task,
    List<int> answers,
    String submissionId,
  ) async {
    if (_submissions.containsKey(submissionId)) {
      return _submissions[submissionId]!;
    }
    if (task.studentId != _user?.id) {
      throw StateError('This task is not yours.');
    }
    if (answers.length != task.material.questions.length) {
      throw StateError('Answer every question.');
    }
    if (_results.any(
      (r) => r.assignmentId == task.id && r.studentId == task.studentId,
    )) {
      throw StateError('This activity has already been submitted.');
    }
    final key = _keys[task.material.id]!;
    final skills = <String, List<int>>{};
    var correct = 0;
    for (var i = 0; i < answers.length; i++) {
      final q = task.material.questions[i];
      if (answers[i] < 0 || answers[i] >= q.options.length) {
        throw StateError('Invalid answer.');
      }
      final ok = answers[i] == key[i];
      if (ok) correct++;
      final c = skills.putIfAbsent(q.skill, () => [0, 0]);
      c[0] += ok ? 1 : 0;
      c[1]++;
    }
    final result = ReadingResult(
      id: submissionId,
      assignmentId: task.id,
      studentId: task.studentId,
      title: task.material.title,
      correct: correct,
      total: answers.length,
      skills: skills,
      feedback: _explanations[task.material.id]!,
      attemptNumber: 1,
      createdAt: DateTime.now(),
      materialId: task.material.id,
      grade: task.material.grade,
      difficulty: task.material.difficulty,
      language: task.material.language,
    );
    _results.add(result);
    _submissions[submissionId] = result;
    return result;
  }

  @override
  Future<void> publish({
    required String title,
    required String passage,
    required int grade,
    required String difficulty,
    required List<ReadingQuestion> questions,
    required List<int> keys,
    required List<String> explanations,
    Map<String, String> vocabulary = const {},
  }) async {
    if (_user?.role != UserRole.teacher) {
      throw StateError('Teacher access required.');
    }
    final id = 'material-${++_sequence}';
    _materials.add(
      ReadingMaterial(
        id: id,
        title: title,
        passage: passage,
        grade: grade,
        difficulty: difficulty,
        questions: List.of(questions),
        vocabulary: Map.of(vocabulary),
      ),
    );
    _keys[id] = List.of(keys);
    _explanations[id] = List.of(explanations);
  }

  void _addPracticeSamples() {
    final samples = [
      (
        'library-v1',
        'The library after class',
        8,
        'The school library usually closed when lessons ended. Several students asked for more time because their homes were noisy. The librarian suggested a two-week trial with volunteer teachers supervising the room. Students recorded attendance and returned borrowed books before leaving. At the end of the trial, the records showed that the room was used regularly. The school agreed to keep it open on selected afternoons.',
        'Why did students ask for more library time?',
        [
          'Their homes were noisy.',
          'They wanted fewer books.',
          'They wanted to skip lessons.',
        ],
        0,
      ),
      (
        'survey-v1',
        'Listening before deciding',
        9,
        'A student council planned to replace a shaded seating area with bicycle racks. Before voting, it surveyed students and counted parked bicycles for a week. The survey showed that both facilities mattered. Members revised their plan: they would place the racks beside an unused wall and preserve the shaded seats. They published the counts and explained the decision so classmates could review the evidence.',
        'What did the council preserve?',
        ['An unused bicycle', 'The shaded seats', 'A closed classroom'],
        1,
      ),
      (
        'news-v1',
        'A headline worth checking',
        10,
        'A message claiming that classes were cancelled spread through a group chat. The screenshot contained no date and did not identify its author. Instead of forwarding it, Paolo checked the school’s official notice board and asked the class adviser. The adviser explained that the screenshot came from an older announcement. Paolo shared the current notice with his classmates and included its date. The experience reminded the group to examine the source and context of a claim before repeating it.',
        'Why was the screenshot misleading?',
        [
          'It showed a current notice.',
          'It named every teacher.',
          'It came from an older announcement.',
        ],
        2,
      ),
    ];
    for (final sample in samples) {
      final m = ReadingMaterial(
        id: sample.$1,
        title: sample.$2,
        passage: sample.$4,
        grade: sample.$3,
        difficulty: 'Introductory',
        vocabulary: sample.$3 == 8
            ? {'trial': 'A limited period used to try an idea.'}
            : sample.$3 == 9
            ? {'survey': 'A set of questions used to collect people’s views.'}
            : {'context': 'Information surrounding an event or statement.'},
        questions: [
          ReadingQuestion(sample.$5, sample.$6, 'Supporting details'),
        ],
      );
      _materials.add(m);
      _keys[m.id] = [sample.$7];
      _explanations[m.id] = [
        'Return to the passage: the detail is stated in the text.',
      ];
    }
  }

  void _seed() {
    const passage =
        'When the school garden began to dry out, Mira noticed that the tap near the gate was leaking. '
        'Some classmates wanted to water the plants more often. Mira suggested fixing the leak and collecting rainwater instead.\n\n'
        'Their teacher helped them place covered containers beneath a clean roof gutter. The class used the collected water for the garden. '
        'They also asked the caretaker to repair the tap. After two weeks, the plants looked healthier, and less water was wasted.\n\n'
        'Mira wrote down how much rainwater they collected each day. During dry weeks, the class saved the remaining water for the youngest plants. '
        'The project showed them that caring for a garden also meant caring for the resources it needed.';
    final questions = [
      const ReadingQuestion('What is the main idea of the passage?', [
        'A garden needs a new gate.',
        'Students solved a garden problem by using water carefully.',
        'Rain falls every day.',
      ], 'Main idea'),
      const ReadingQuestion('What did the caretaker repair?', [
        'The leaking tap',
        'The roof',
        'The containers',
      ], 'Supporting details'),
      const ReadingQuestion(
        'Why did the class save water for the youngest plants?',
        [
          'They probably needed extra care.',
          'They had no older plants.',
          'The teacher banned watering.',
        ],
        'Inference',
      ),
      const ReadingQuestion(
        'What does “resources” mean in the last sentence?',
        [
          'School prizes',
          'Things needed to support an activity',
          'Written questions',
        ],
        'Vocabulary',
      ),
      const ReadingQuestion(
        'Which action best supports careful use of water?',
        [
          'Leaving the tap open',
          'Throwing away extra rainwater',
          'Recording and saving collected rainwater',
        ],
        'Supporting details',
      ),
    ];
    _materials.add(
      ReadingMaterial(
        id: 'garden-v1',
        title: 'A garden, a small change',
        passage: passage,
        grade: 7,
        difficulty: 'Introductory',
        questions: questions,
        vocabulary: {
          'collect': 'To gather things together.',
          'resources': 'Useful supplies or things needed for a purpose.',
        },
      ),
    );
    _keys['garden-v1'] = [1, 0, 0, 1, 2];
    _explanations['garden-v1'] = [
      'The class improves the garden by reducing waste and collecting rainwater.',
      'The passage says the caretaker repaired the tap.',
      'Saving water for young plants suggests they need special care.',
      'Here, resources means supplies such as water.',
      'Recording and saving water helps the class use it carefully.',
    ];
  }
}
