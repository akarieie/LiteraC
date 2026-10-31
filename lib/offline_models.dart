import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'domain.dart';

String offlineScope(String project, String uid) => jsonEncode([project, uid]);

Object? _canonical(Object? value) {
  if (value is Map) {
    final keys = value.keys.cast<String>().toList()..sort();
    return {for (final key in keys) key: _canonical(value[key])};
  }
  if (value is List) return value.map(_canonical).toList();
  return value;
}

String _digest(Object value) =>
    sha256.convert(utf8.encode(jsonEncode(_canonical(value)))).toString();

Map<String, dynamic> _materialMap(ReadingMaterial m) => {
  'id': m.id,
  'title': m.title,
  'passage': m.passage,
  'grade': m.grade,
  'difficulty': m.difficulty,
  'language': m.language,
  'vocabulary': m.vocabulary,
  'questions': m.questions.map((q) => q.toMap()).toList(),
};

String downloadSignature(OfflineDownload d) =>
    _digest(_materialMap(d.task.material));

Map<String, dynamic> encodeDownload(OfflineDownload d) {
  final r = d.result;
  return {
    'schema': 1,
    'id': d.task.id,
    'studentId': d.task.studentId,
    'classId': d.task.classId,
    if (d.task.readAloudMode != null) 'readAloudMode': d.task.readAloudMode,
    'submitted': d.task.submitted,
    'dueAtMs': d.task.dueAt?.millisecondsSinceEpoch,
    'savedAtMs': d.savedAt.millisecondsSinceEpoch,
    'signature': downloadSignature(d),
    'material': _materialMap(d.task.material),
    'result': r == null
        ? null
        : {
            'id': r.id,
            'assignmentId': r.assignmentId,
            'studentId': r.studentId,
            'materialId': r.materialId,
            'title': r.title,
            'grade': r.grade,
            'difficulty': r.difficulty,
            'language': r.language,
            'correct': r.correct,
            'total': r.total,
            'skills': r.skills,
            'feedback': r.feedback,
            'attemptNumber': r.attemptNumber,
            'createdAtMs': r.createdAt.millisecondsSinceEpoch,
          },
  };
}

bool _text(Object? value, int max) =>
    value is String && value.trim().isNotEmpty && value.length <= max;

void _require(bool valid) {
  if (!valid) {
    throw const FormatException('Download is incomplete or unreadable.');
  }
}

OfflineDownload decodeDownload(Map<String, dynamic> data) {
  try {
    _require(data['schema'] == 1 && _text(data['id'], 1500));
    _require(_text(data['studentId'], 128) && data['classId'] is String);
    _require(data['submitted'] is bool && data['savedAtMs'] is int);
    _require(
      data['readAloudMode'] == null ||
          ['practice', 'assessed'].contains(data['readAloudMode']),
    );
    _require(data['dueAtMs'] == null || data['dueAtMs'] is int);
    final m = Map<String, dynamic>.from(data['material'] as Map);
    _require(_text(m['id'], 1500) && _text(m['title'], 200));
    _require(_text(m['passage'], 20000) && [7, 8, 9, 10].contains(m['grade']));
    _require(
      ['Introductory', 'Developing', 'Challenging'].contains(m['difficulty']),
    );
    _require(m['language'] == 'English');
    final words = Map<String, String>.from(m['vocabulary'] as Map);
    _require(
      words.length <= 20 &&
          words.entries.every((e) => _text(e.key, 100) && _text(e.value, 1000)),
    );
    final rawQuestions = m['questions'] as List;
    _require(rawQuestions.isNotEmpty && rawQuestions.length <= 10);
    final questions = rawQuestions.map((raw) {
      final q = Map<String, dynamic>.from(raw as Map);
      _require(_text(q['prompt'], 1000));
      final options = List<String>.from(q['options'] as List);
      _require(options.length == 3 && options.every((o) => _text(o, 500)));
      _require(
        [
          'Main idea',
          'Supporting details',
          'Inference',
          'Vocabulary',
        ].contains(q['skill']),
      );
      return ReadingQuestion(
        q['prompt'] as String,
        options,
        q['skill'] as String,
      );
    }).toList();
    final material = ReadingMaterial(
      id: m['id'] as String,
      title: m['title'] as String,
      passage: m['passage'] as String,
      grade: m['grade'] as int,
      difficulty: m['difficulty'] as String,
      language: m['language'] as String,
      vocabulary: words,
      questions: questions,
    );
    final task = ReadingTask(
      data['id'] as String,
      material,
      data['studentId'] as String,
      classId: data['classId'] as String,
      readAloudMode: data['readAloudMode'] as String?,
      submitted: data['submitted'] as bool,
      dueAt: data['dueAtMs'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(data['dueAtMs'] as int),
    );
    ReadingResult? result;
    if (data['result'] != null) {
      final r = Map<String, dynamic>.from(data['result'] as Map);
      _require(
        _text(r['id'], 1500) &&
            r['assignmentId'] == task.id &&
            r['studentId'] == task.studentId,
      );
      _require(r['materialId'] == material.id && r['title'] == material.title);
      _require(
        r['grade'] == material.grade &&
            r['difficulty'] == material.difficulty &&
            r['language'] == material.language,
      );
      _require(
        r['correct'] is int &&
            r['total'] == questions.length &&
            r['correct'] >= 0 &&
            r['correct'] <= r['total'],
      );
      _require(
        r['attemptNumber'] == 1 && r['createdAtMs'] is int && task.submitted,
      );
      final skills = (r['skills'] as Map).map(
        (k, v) => MapEntry(k as String, List<int>.from(v as List)),
      );
      _require(
        skills.entries.every(
          (e) =>
              [
                'Main idea',
                'Supporting details',
                'Inference',
                'Vocabulary',
              ].contains(e.key) &&
              e.value.length == 2 &&
              e.value[0] >= 0 &&
              e.value[1] >= e.value[0] &&
              e.value[1] <= questions.length,
        ),
      );
      final feedback = List<String>.from(r['feedback'] as List);
      _require(feedback.length == questions.length);
      result = ReadingResult(
        id: r['id'] as String,
        assignmentId: task.id,
        studentId: task.studentId,
        materialId: material.id,
        title: material.title,
        grade: material.grade,
        difficulty: material.difficulty,
        language: material.language,
        correct: r['correct'] as int,
        total: r['total'] as int,
        skills: skills,
        feedback: feedback,
        attemptNumber: 1,
        createdAt: DateTime.fromMillisecondsSinceEpoch(r['createdAtMs'] as int),
      );
    }
    final d = OfflineDownload(
      task: task,
      result: result,
      savedAt: DateTime.fromMillisecondsSinceEpoch(
        data['savedAtMs'] as int,
        isUtc: true,
      ),
    );
    _require(data['signature'] == downloadSignature(d));
    return d;
  } on FormatException {
    rethrow;
  } catch (_) {
    throw const FormatException('Download is incomplete or unreadable.');
  }
}

class OfflineProfile {
  const OfflineProfile(this.user, this.verifiedAt);
  final ReaderUser user;
  final DateTime verifiedAt;
}

Map<String, dynamic> encodeOfflineProfile(ReaderUser user, DateTime time) => {
  'schema': 1,
  'id': user.id,
  'name': user.name,
  'role': user.role.name,
  'email': user.email,
  'verifiedAtMs': time.millisecondsSinceEpoch,
};

OfflineProfile decodeOfflineProfile(Map<String, dynamic> data, String uid) {
  _require(data['schema'] == 1 && data['id'] == uid && _text(uid, 128));
  _require(
    _text(data['name'], 80) && ['student', 'teacher'].contains(data['role']),
  );
  _require(data['email'] is String && data['verifiedAtMs'] is int);
  return OfflineProfile(
    ReaderUser(
      uid,
      data['name'] as String,
      data['role'] == 'teacher' ? UserRole.teacher : UserRole.student,
      email: data['email'] as String,
    ),
    DateTime.fromMillisecondsSinceEpoch(
      data['verifiedAtMs'] as int,
      isUtc: true,
    ),
  );
}

bool offlineNetworkFailure(String code) => [
  'unavailable',
  'network-request-failed',
  'deadline-exceeded',
].contains(code);
