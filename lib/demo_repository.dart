import 'domain.dart';
import 'auth.dart';

class DemoRepository implements ReadingRepository {
  ReaderUser? _user;
  final _classes = <ClassRoom>[];
  final _tasks = <ReadingTask>[];
  final _results = <ReadingResult>[];
  final _requests = <Map<String, String>>[];
  final _materials = <ReadingMaterial>[];
  final _keys = <String, List<int>>{};
  final _explanations = <String, List<String>>{};
  final _submissions = <String, ReadingResult>{};
  int _sequence = 0;
  DemoRepository() {
    _classes.add(
      const ClassRoom('class-demo', 'Grade 7 • Reading circle', 'READ710', [
        'student-demo',
      ]),
    );
    _seed();
    _tasks.add(ReadingTask('task-demo', _materials.first, 'student-demo'));
  }
  @override
  bool get isDemo => true;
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
        ? const ReaderUser('teacher-demo', 'Teacher', UserRole.teacher)
        : const ReaderUser('student-demo', 'Alex', UserRole.student);
    return _user!;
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
    if (room == null) throw StateError('Class code not found.');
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
  Future<void> assign(String materialId, String classId) async {
    final m = _materials.firstWhere((m) => m.id == materialId);
    final c = _classes.firstWhere((c) => c.id == classId);
    if (c.students.isEmpty) {
      throw StateError('Approve at least one student first.');
    }
    for (final student in c.students) {
      _tasks.add(ReadingTask('task-${++_sequence}', m, student));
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
  }) async {
    final id = 'material-${++_sequence}';
    _materials.add(
      ReadingMaterial(
        id: id,
        title: title,
        passage: passage,
        grade: grade,
        difficulty: difficulty,
        questions: List.of(questions),
      ),
    );
    _keys[id] = List.of(keys);
    _explanations[id] = List.of(explanations);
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
        difficulty: 'Teacher-selected: introductory',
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
