import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'domain.dart';
import 'auth.dart';

class FirebaseReadingRepository implements ReadingRepository {
  final _auth = FirebaseAuth.instance;
  final _db = FirebaseFirestore.instance;
  final _functions = FirebaseFunctions.instance;
  ReaderUser? _user;
  @override
  bool get isDemo => false;
  Future<dynamic> _call(String name, Map<String, dynamic> data) async {
    try {
      return (await _functions.httpsCallable(name).call<dynamic>(data)).data;
    } on FirebaseFunctionsException catch (e) {
      throw StateError(e.message ?? 'Could not complete this action.');
    }
  }

  @override
  Future<ReaderUser?> currentUser() async {
    final authUser = await _auth.authStateChanges().first;
    if (authUser == null) return null;
    final doc = await _db.collection('users').doc(authUser.uid).get();
    final m = doc.data();
    if (m == null ||
        !['student', 'teacher'].contains(m['role']) ||
        m['displayName'] is! String) {
      throw const AuthenticationFailure('account-not-provisioned');
    }
    return _user = ReaderUser(
      authUser.uid,
      m['displayName'] as String,
      m['role'] == 'teacher' ? UserRole.teacher : UserRole.student,
    );
  }

  @override
  Future<ReaderUser> signIn(String email, String password) async {
    try {
      await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      try {
        return (await currentUser())!;
      } catch (_) {
        await _auth.signOut();
        rethrow;
      }
    } on FirebaseAuthException catch (e) {
      throw AuthenticationFailure(e.code);
    } on FirebaseException catch (e) {
      throw AuthenticationFailure(e.code);
    }
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (e) {
      // Keep the confirmation neutral, including on older project settings
      // where the provider may report that an email is not registered.
      if (e.code == 'user-not-found') return;
      throw AuthenticationFailure(e.code);
    }
  }

  @override
  Future<void> signOut() async {
    _user = null;
    await _auth.signOut();
  }

  ReadingMaterial _material(String id, Map<String, dynamic> m) =>
      ReadingMaterial(
        id: id,
        title: m['title'] as String,
        passage: m['passage'] as String,
        grade: m['grade'] as int,
        difficulty: m['difficulty'] as String,
        questions: (m['questions'] as List)
            .map(
              (q) =>
                  ReadingQuestion.fromMap(Map<String, dynamic>.from(q as Map)),
            )
            .toList(),
        vocabulary: Map<String, String>.from(m['vocabulary'] as Map? ?? {}),
        language: m['language'] as String? ?? 'English',
      );
  ReadingResult _result(String id, Map<String, dynamic> m) => ReadingResult(
    id: id,
    assignmentId: m['assignmentId'] as String,
    studentId: m['studentId'] as String,
    title: m['title'] as String,
    correct: m['correct'] as int,
    total: m['total'] as int,
    skills: (m['skills'] as Map).map(
      (k, v) => MapEntry(k as String, List<int>.from(v as List)),
    ),
    feedback: List<String>.from(m['feedback'] as List),
    attemptNumber: m['attemptNumber'] as int,
    materialId: m['materialId'] as String? ?? '',
    grade: m['grade'] as int? ?? 7,
    difficulty: m['difficulty'] as String? ?? 'Introductory',
    language: m['language'] as String? ?? 'English',
    createdAt: DateTime.fromMillisecondsSinceEpoch(
      (m['createdAtMs'] as num).toInt(),
    ),
  );
  @override
  Future<List<ReadingMaterial>> materials() async {
    final docs = await _db
        .collection('materials')
        .where('teacherId', isEqualTo: _user!.id)
        .get();
    return docs.docs.map((d) => _material(d.id, d.data())).toList();
  }

  @override
  Future<List<ReadingTask>> tasks() async {
    final field = _user!.role == UserRole.teacher ? 'teacherId' : 'studentId';
    final docs = await _db
        .collection('assignments')
        .where(field, isEqualTo: _user!.id)
        .get();
    // Assignment snapshots contain only student-visible material content.
    return docs.docs.map((d) {
      final m = d.data();
      return ReadingTask(
        d.id,
        _material(
          m['materialId'] as String,
          Map<String, dynamic>.from(m['material'] as Map),
        ),
        m['studentId'] as String,
        classId: m['classId'] as String? ?? '',
        dueAt: m['dueAtMs'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(
                (m['dueAtMs'] as num).toInt(),
              ),
      );
    }).toList();
  }

  @override
  Future<List<ReadingResult>> results() async {
    final field = _user!.role == UserRole.teacher ? 'teacherId' : 'studentId';
    final docs = await _db
        .collection('attempts')
        .where(field, isEqualTo: _user!.id)
        .get();
    return docs.docs.map((d) => _result(d.id, d.data())).toList();
  }

  @override
  Future<List<ClassRoom>> classes() async {
    final docs = await _db
        .collection('classes')
        .where('teacherId', isEqualTo: _user!.id)
        .get();
    return docs.docs
        .map(
          (d) => ClassRoom(
            d.id,
            d['name'] as String,
            d['code'] as String,
            List<String>.from(d['students'] as List),
            studentNames: Map<String, String>.from(
              d.data()['studentNames'] as Map? ?? {},
            ),
          ),
        )
        .toList();
  }

  @override
  Future<void> requestJoin(String code) async {
    await _call('requestJoin', {'code': code.trim().toUpperCase()});
  }

  @override
  Future<List<Map<String, String>>> joinRequests() async {
    final docs = await _db
        .collection('joinRequests')
        .where('teacherId', isEqualTo: _user!.id)
        .get();
    return docs.docs
        .map(
          (d) => {
            'classId': d['classId'] as String,
            'studentId': d['studentId'] as String,
            'name': d['name'] as String,
          },
        )
        .toList();
  }

  @override
  Future<void> approveJoin(String classId, String studentId) async {
    await _call('approveJoin', {'classId': classId, 'studentId': studentId});
  }

  @override
  Future<void> createClass(String name) async {
    await _call('createClass', {'name': name});
  }

  @override
  Future<void> assign(
    String materialId,
    String classId, {
    String? studentId,
    DateTime? dueAt,
  }) async {
    await _call('assignMaterial', {
      'materialId': materialId,
      'classId': classId,
      if (studentId != null) 'studentId': studentId,
      if (dueAt != null) 'dueAtMs': dueAt.millisecondsSinceEpoch,
    });
  }

  @override
  Future<ReadingResult> submit(
    ReadingTask task,
    List<int> answers,
    String submissionId,
  ) async {
    final m = Map<String, dynamic>.from(
      await _call('submitQuiz', {
            'assignmentId': task.id,
            'answers': answers,
            'submissionId': submissionId,
          })
          as Map,
    );
    return _result(m['id'] as String, m);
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
    await _call('publishMaterial', {
      'title': title,
      'passage': passage,
      'grade': grade,
      'difficulty': difficulty,
      'questions': questions.map((q) => q.toMap()).toList(),
      'keys': keys,
      'explanations': explanations,
      'vocabulary': vocabulary,
    });
  }
}
