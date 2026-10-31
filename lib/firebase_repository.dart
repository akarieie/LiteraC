import 'dart:async';
import 'dart:math';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'grading.dart';
import 'domain.dart';
import 'auth.dart';
import 'local_work.dart';
import 'offline_models.dart';
import 'offline_session.dart';
import 'sqlite_work_store.dart';
import 'submission_outbox.dart';
import 'submission_transport.dart';
import 'recording_service.dart';

class FirebaseReadingRepository
    implements ReadingRepository, QueuedSubmissionSender, RecordingProvider {
  FirebaseReadingRepository({this.recordings});
  @override
  final RecordingService? recordings;
  final _auth = FirebaseAuth.instance;
  final _db = FirebaseFirestore.instance;
  ReaderUser? _user;
  final WorkStore _work = FileWorkStore();
  final WorkStore _downloads = SqliteWorkStore();
  DateTime? _offlineVerifiedAt;
  static const _project = String.fromEnvironment('FIREBASE_PROJECT_ID');
  @override
  WorkSession? get downloadedWork =>
      _user == null || _auth.currentUser?.uid != _user!.id
      ? null
      : _downloads.forAccount(offlineScope(_project, _user!.id));
  @override
  DateTime? get offlineProfileVerifiedAt => _offlineVerifiedAt;
  @override
  bool get isDemo => false;
  @override
  WorkSession? get localWork => _user == null
      ? null
      : _work.forAccount(
          '${const String.fromEnvironment('FIREBASE_PROJECT_ID')}:${_user!.id}',
        );
  @override
  Future<ReaderUser?> currentUser() async {
    final authUser = await _auth.authStateChanges().first;
    _user = null;
    _offlineVerifiedAt = null;
    if (authUser == null) return null;
    final session = _downloads.forAccount(offlineScope(_project, authUser.uid));
    final loaded = await resolveOfflineProfile(
      uid: authUser.uid,
      isCurrentSession: () => _auth.currentUser?.uid == authUser.uid,
      readCached: () => session.read('profiles', authUser.uid),
      writeCached: (data) => session.write('profiles', authUser.uid, data),
      verifyOnline: () async {
        try {
          final doc = await _db
              .collection('users')
              .doc(authUser.uid)
              .get(const GetOptions(source: Source.server))
              .timeout(const Duration(seconds: 8));
          final m = doc.data();
          if (m == null ||
              !['student', 'teacher'].contains(m['role']) ||
              m['displayName'] is! String) {
            throw const AuthenticationFailure('account-not-provisioned');
          }
          return ReaderUser(
            authUser.uid,
            m['displayName'] as String,
            m['role'] == 'teacher' ? UserRole.teacher : UserRole.student,
            email: authUser.email ?? '',
          );
        } on FirebaseException catch (e) {
          throw AuthenticationFailure(e.code);
        } on TimeoutException {
          throw const AuthenticationFailure('deadline-exceeded');
        }
      },
    );
    _offlineVerifiedAt = loaded.fromCache ? loaded.profile.verifiedAt : null;
    return _user = loaded.profile.user;
  }

  @override
  Future<OfflineDownload> fetchDownload(String assignmentId) async {
    final user = _user;
    if (user == null || user.role != UserRole.student) {
      throw const AuthenticationFailure('invalid-credential');
    }
    const online = GetOptions(source: Source.server);
    final assignment = await _db
        .collection('assignments')
        .doc(assignmentId)
        .get(online);
    final m = assignment.data();
    if (m == null || m['studentId'] != user.id) {
      throw StateError('This activity is no longer available.');
    }
    final submission = await _db
        .collection('submissions')
        .doc(assignmentId)
        .get(online);
    final result = await _db
        .collection('attempts')
        .doc(assignmentId)
        .get(online);
    if (_user?.id != user.id || _auth.currentUser?.uid != user.id) {
      throw const AuthenticationFailure('invalid-credential');
    }
    final bundle = OfflineDownload(
      task: ReadingTask(
        assignmentId,
        _material(
          m['materialId'] as String,
          Map<String, dynamic>.from(m['material'] as Map),
        ),
        user.id,
        classId: m['classId'] as String? ?? '',
        readAloudMode: m['readAloudMode'] as String?,
        submitted: submission.exists || result.exists,
        dueAt: m['dueAtMs'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(
                (m['dueAtMs'] as num).toInt(),
              ),
      ),
      result: result.exists ? _result(result.id, result.data()!) : null,
      savedAt: DateTime.now(),
    );
    return decodeDownload(encodeDownload(bundle));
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
      } on AuthenticationFailure catch (e) {
        // Keep the authenticated session solely to finish a missing profile.
        if (e.code != 'account-not-provisioned') {
          await _auth.signOut();
        }
        rethrow;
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
  Future<ReaderUser> signUp(
    String name,
    String email,
    String password,
    UserRole role,
  ) async {
    if (validateDisplayName(name) != null ||
        validateEmail(email) != null ||
        validateRegistrationPassword(password) != null) {
      throw const AuthenticationFailure('invalid-registration');
    }
    try {
      await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      throw AuthenticationFailure(e.code);
    }
    // Auth and Firestore cannot commit together. Preserve the new Auth account
    // if profile creation fails; the form/sign-in flow can safely finish it.
    try {
      return await completeProfile(name, role);
    } catch (_) {
      throw const AuthenticationFailure('profile-incomplete');
    }
  }

  @override
  Future<ReaderUser> completeProfile(String name, UserRole role) async {
    if (validateDisplayName(name) != null) {
      throw const AuthenticationFailure('invalid-registration');
    }
    final account = _auth.currentUser;
    if (account == null) {
      throw const AuthenticationFailure('invalid-credential');
    }
    final ref = _db.collection('users').doc(account.uid);
    try {
      await _db.runTransaction((tx) async {
        final existing = await tx.get(ref);
        if (!existing.exists) {
          tx.set(ref, {'displayName': name.trim(), 'role': role.name});
        }
      });
      return (await currentUser())!;
    } on FirebaseException catch (e) {
      throw AuthenticationFailure(e.code);
    }
  }

  @override
  Future<ReaderUser> updateDisplayName(String name) async {
    if (validateDisplayName(name) != null) {
      throw const AuthenticationFailure('invalid-registration');
    }
    final account = _auth.currentUser;
    if (account == null) {
      throw const AuthenticationFailure('invalid-credential');
    }
    try {
      await _db.collection('users').doc(account.uid).update({
        'displayName': name.trim(),
      });
      return (await currentUser())!;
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
      if (e.code == 'user-not-found') {
        return;
      }
      throw AuthenticationFailure(e.code);
    }
  }

  @override
  Future<void> signOut() async {
    await _auth.signOut();
    _user = null;
    _offlineVerifiedAt = null;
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
      m['createdAt'] is Timestamp
          ? (m['createdAt'] as Timestamp).millisecondsSinceEpoch
          : (m['createdAtMs'] as num).toInt(),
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
    final submissions = await _db
        .collection('submissions')
        .where(field, isEqualTo: _user!.id)
        .get();
    final submitted = submissions.docs.map((d) => d.id).toSet();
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
        readAloudMode: m['readAloudMode'] as String?,
        submitted: submitted.contains(d.id),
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
    if (_user!.role == UserRole.teacher) {
      await _gradePending();
    }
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
    final roomCode = await _db
        .collection('classCodes')
        .doc(code.trim().toUpperCase())
        .get();
    if (!roomCode.exists) {
      throw StateError('Class code not found.');
    }
    final c = roomCode.data()!;
    final classId = c['classId'] as String;
    final ref = _db.collection('joinRequests').doc('${classId}_${_user!.id}');
    await _db.runTransaction((tx) async {
      if ((await tx.get(ref)).exists) {
        return;
      }
      tx.set(ref, {
        'classId': classId,
        'studentId': _user!.id,
        'teacherId': c['teacherId'],
        'name': _user!.name,
      });
    });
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
    final room = _db.collection('classes').doc(classId);
    final request = _db.collection('joinRequests').doc('${classId}_$studentId');
    await _db.runTransaction((tx) async {
      final c = (await tx.get(room)).data()!;
      final j = (await tx.get(request)).data();
      if (j == null) {
        throw StateError('This request is no longer waiting.');
      }
      final students = List<String>.from(c['students'] as List);
      if (students.length >= 100) {
        throw StateError('Class limit is 100 students.');
      }
      if (!students.contains(studentId)) students.add(studentId);
      tx.update(room, {
        'students': students,
        'studentNames': {
          ...Map<String, dynamic>.from(c['studentNames'] as Map),
          studentId: j['name'],
        },
      });
      tx.delete(request);
    });
  }

  @override
  Future<void> createClass(String name) async {
    name = name.trim();
    if (name.isEmpty || name.length > 100) {
      throw StateError('Enter a class name up to 100 characters.');
    }
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final random = Random.secure();
    for (var retry = 0; retry < 5; retry++) {
      final code = List.generate(
        8,
        (_) => alphabet[random.nextInt(alphabet.length)],
      ).join();
      final room = _db.collection('classes').doc();
      final codeRef = _db.collection('classCodes').doc(code);
      final created = await _db.runTransaction((tx) async {
        if ((await tx.get(codeRef)).exists) {
          return false;
        }
        tx.set(room, {
          'teacherId': _user!.id,
          'name': name,
          'code': code,
          'students': <String>[],
          'studentNames': <String, String>{},
        });
        tx.set(codeRef, {'teacherId': _user!.id, 'classId': room.id});
        return true;
      });
      if (created) {
        return;
      }
    }
    throw StateError('Could not create a class code. Try again.');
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
    final room = (await _db.collection('classes').doc(classId).get()).data()!;
    final material = (await _db.collection('materials').doc(materialId).get())
        .data()!;
    final enrolled = List<String>.from(room['students'] as List);
    if (studentId != null && !enrolled.contains(studentId)) {
      throw StateError('Student is not enrolled.');
    }
    final targets = studentId == null ? enrolled : [studentId];
    if (targets.isEmpty) {
      throw StateError('Approve a student before assigning.');
    }
    if (dueAt != null &&
        (!dueAt.isAfter(DateTime.now()) ||
            dueAt.isAfter(DateTime.now().add(const Duration(days: 366))))) {
      throw StateError('Choose a future due date within 366 days.');
    }
    final refs = targets
        .map(
          (id) =>
              _db.collection('assignments').doc('${classId}_${materialId}_$id'),
        )
        .toList();
    await _db.runTransaction((tx) async {
      final existing = <bool>[];
      for (final ref in refs) {
        existing.add((await tx.get(ref)).exists);
      }
      if (existing.every((e) => e)) {
        throw StateError('The selected students already have this passage.');
      }
      for (var i = 0; i < refs.length; i++) {
        if (existing[i]) {
          continue;
        }
        tx.set(refs[i], {
          'teacherId': _user!.id,
          'studentId': targets[i],
          'classId': classId,
          'materialId': materialId,
          'material': material,
          'dueAtMs': dueAt?.millisecondsSinceEpoch,
          'readAloudMode': ?readAloudMode,
        });
      }
    });
  }

  @override
  Future<ReadingResult> submit(
    ReadingTask task,
    List<int> answers,
    String submissionId,
  ) async {
    final attempt = _db.collection('attempts').doc(task.id);
    final previous = await attempt.get();
    if (previous.exists) {
      return _result(previous.id, previous.data()!);
    }
    final assignment = (await _db.collection('assignments').doc(task.id).get())
        .data()!;
    if (answers.length != task.material.questions.length ||
        answers.any((a) => a < 0 || a > 2)) {
      throw StateError('Answer every question before submitting.');
    }
    final ref = _db.collection('submissions').doc(task.id);
    await _db.runTransaction((tx) async {
      if ((await tx.get(ref)).exists) {
        return;
      }
      tx.set(ref, {
        'assignmentId': task.id,
        'studentId': _user!.id,
        'teacherId': assignment['teacherId'],
        'answers': answers,
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
    throw const SubmissionPending();
  }

  @override
  Future<SendReceipt> sendQueued(OutboxEntry entry) async {
    final uid = entry.bundle.task.studentId;
    void guard() {
      if (_user?.id != uid || _auth.currentUser?.uid != uid) {
        throw const SendFailure('unauthenticated');
      }
    }

    ReadingTask taskFrom(Map<String, dynamic> m) => ReadingTask(
      entry.id,
      _material(
        m['materialId'] as String,
        Map<String, dynamic>.from(m['material'] as Map),
      ),
      m['studentId'] as String,
      classId: m['classId'] as String? ?? '',
      readAloudMode: m['readAloudMode'] as String?,
    );
    const online = GetOptions(source: Source.server);
    try {
      guard();
      final assignmentRef = _db.collection('assignments').doc(entry.id);
      final assignment = await assignmentRef.get(online);
      guard();
      if (!assignment.exists) throw const SendFailure('missing');
      verifyQueuedActivity(entry, taskFrom(assignment.data()!));
      final submissionRef = _db.collection('submissions').doc(entry.id);
      // Firestore transactions require a connection. Reconcile and revalidate
      // in the same transaction that creates the deterministic submission.
      await _db.runTransaction((tx) async {
        guard();
        final fresh = await tx.get(assignmentRef);
        guard();
        final data = fresh.data();
        if (data == null) throw const SendFailure('missing');
        verifyQueuedActivity(entry, taskFrom(data));
        final previous = await tx.get(submissionRef);
        guard();
        if (previous.exists) {
          final old = previous.data()!;
          if (old['studentId'] != uid || old['assignmentId'] != entry.id) {
            throw const SendFailure('permission-denied');
          }
          try {
            verifyAcceptedAnswers(entry.answers, old['answers']);
          } on SendFailure {
            throw SendFailure(
              'conflict',
              serverStatus: old['status'] == 'graded'
                  ? 'Graded'
                  : 'Awaiting grading',
            );
          }
          return;
        }
        tx.set(submissionRef, {
          'assignmentId': entry.id,
          'studentId': uid,
          'teacherId': data['teacherId'],
          'answers': entry.answers,
          'status': 'pending',
          'createdAt': FieldValue.serverTimestamp(),
        });
      });
      guard();
      // A post-transaction server read proves receipt; cache is insufficient.
      final accepted = await submissionRef.get(online);
      guard();
      final data = accepted.data();
      if (data == null || data['studentId'] != uid) {
        throw const SendFailure('permission-denied');
      }
      verifyAcceptedAnswers(entry.answers, data['answers']);
      final result = await _db.collection('attempts').doc(entry.id).get(online);
      guard();
      return SendReceipt(
        result: result.exists ? _result(result.id, result.data()!) : null,
      );
    } on FirebaseException catch (e) {
      throw SendFailure(e.code);
    }
  }

  // Only the authenticated teacher can read keys and create graded records.
  // A transaction atomically records one result and closes the pending submission.
  Future<void> _gradePending() async {
    final pending = await _db
        .collection('submissions')
        .where('teacherId', isEqualTo: _user!.id)
        .where('status', isEqualTo: 'pending')
        .limit(100)
        .get();
    for (final doc in pending.docs) {
      try {
        await _db.runTransaction((tx) async {
          final submission = (await tx.get(doc.reference)).data()!;
          if (submission['status'] != 'pending') {
            return;
          }
          final ref = _db.collection('attempts').doc(doc.id);
          final existing = await tx.get(ref);
          if (existing.exists) {
            return;
          }
          final assignment = (await tx.get(
            _db.collection('assignments').doc(doc.id),
          )).data()!;
          final key = (await tx.get(
            _db
                .collection('answerKeys')
                .doc(assignment['materialId'] as String),
          )).data()!;
          final result = gradeSubmission(
            assignment,
            List<int>.from(submission['answers'] as List),
            key,
          );
          tx.set(ref, {
            ...result,
            'assignmentId': doc.id,
            'createdAt': FieldValue.serverTimestamp(),
          });
          tx.update(doc.reference, {'status': 'graded'});
        });
      } on FirebaseException catch (e) {
        if (!['permission-denied', 'aborted'].contains(e.code)) rethrow;
        // Another teacher session may have committed the immutable result.
        final saved = await _db
            .collection('attempts')
            .doc(doc.id)
            .get(const GetOptions(source: Source.server));
        final submission = await doc.reference.get(
          const GetOptions(source: Source.server),
        );
        if (!saved.exists || submission.data()?['status'] != 'graded') rethrow;
      }
    }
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
    final ref = _db.collection('materials').doc();
    final batch = _db.batch();
    batch.set(ref, {
      'teacherId': _user!.id,
      'title': title.trim(),
      'passage': passage.trim(),
      'grade': grade,
      'difficulty': difficulty,
      'language': 'English',
      'questions': questions.map((q) => q.toMap()).toList(),
      'vocabulary': vocabulary,
    });
    batch.set(_db.collection('answerKeys').doc(ref.id), {
      'teacherId': _user!.id,
      'keys': keys,
      'explanations': explanations,
    });
    await batch.commit();
  }
}
