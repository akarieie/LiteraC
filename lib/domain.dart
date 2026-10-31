import 'local_work.dart';

enum UserRole { student, teacher }

class ReaderUser {
  const ReaderUser(this.id, this.name, this.role, {this.email = ''});
  final String id;
  final String name;
  final String email;
  final UserRole role;
}

class ReadingQuestion {
  const ReadingQuestion(this.prompt, this.options, this.skill);
  final String prompt;
  final List<String> options;
  final String skill;
  Map<String, dynamic> toMap() => {
    'prompt': prompt,
    'options': options,
    'skill': skill,
  };
  factory ReadingQuestion.fromMap(Map<String, dynamic> m) => ReadingQuestion(
    m['prompt'] as String,
    List<String>.from(m['options'] as List),
    m['skill'] as String,
  );
}

class ReadingMaterial {
  const ReadingMaterial({
    required this.id,
    required this.title,
    required this.passage,
    required this.grade,
    required this.difficulty,
    required this.questions,
    this.vocabulary = const {},
    this.language = 'English',
  });
  final String id, title, passage, difficulty, language;
  final int grade;
  final List<ReadingQuestion> questions;
  final Map<String, String> vocabulary;
}

class ReadingTask {
  const ReadingTask(
    this.id,
    this.material,
    this.studentId, {
    this.classId = '',
    this.submitted = false,
    this.dueAt,
    this.readAloudMode,
  });
  final String id, studentId;
  final String classId;
  final bool submitted;
  final DateTime? dueAt;
  final String? readAloudMode;
  final ReadingMaterial material;
}

class ReadingResult {
  const ReadingResult({
    required this.id,
    required this.assignmentId,
    required this.studentId,
    required this.title,
    required this.correct,
    required this.total,
    required this.skills,
    required this.feedback,
    required this.attemptNumber,
    required this.createdAt,
    this.materialId = '',
    this.grade = 7,
    this.difficulty = 'Introductory',
    this.language = 'English',
  });
  final String id, assignmentId, studentId, title;
  final int correct, total, attemptNumber;
  final Map<String, List<int>> skills;
  final List<String> feedback;
  final DateTime createdAt;
  final String materialId, difficulty, language;
  final int grade;
  double get percentage => total == 0 ? 0 : correct * 100 / total;
}

class ClassRoom {
  const ClassRoom(
    this.id,
    this.name,
    this.code,
    this.students, {
    this.studentNames = const {},
  });
  final String id, name, code;
  final List<String> students;
  final Map<String, String> studentNames;
  String studentName(String id) => studentNames[id] ?? id;
}

class OfflineDownload {
  const OfflineDownload({
    required this.task,
    required this.savedAt,
    this.result,
  });
  final ReadingTask task;
  final ReadingResult? result;
  final DateTime savedAt;
}

abstract class ReadingRepository {
  bool get isDemo;
  WorkSession? get localWork;
  WorkSession? get downloadedWork;
  DateTime? get offlineProfileVerifiedAt;
  Future<OfflineDownload> fetchDownload(String assignmentId);
  Future<ReaderUser?> currentUser();
  Future<ReaderUser> signIn(String email, String password);
  Future<ReaderUser> signUp(
    String name,
    String email,
    String password,
    UserRole role,
  );
  Future<ReaderUser> completeProfile(String name, UserRole role);
  Future<ReaderUser> updateDisplayName(String name);
  Future<void> signOut();
  Future<void> sendPasswordReset(String email);
  Future<List<ReadingMaterial>> materials();
  Future<List<ReadingTask>> tasks();
  Future<List<ReadingResult>> results();
  Future<List<ClassRoom>> classes();
  Future<void> requestJoin(String code);
  Future<List<Map<String, String>>> joinRequests();
  Future<void> approveJoin(String classId, String studentId);
  Future<void> createClass(String name);
  Future<void> assign(
    String materialId,
    String classId, {
    String? studentId,
    DateTime? dueAt,
    String? readAloudMode,
  });
  Future<ReadingResult> submit(
    ReadingTask task,
    List<int> answers,
    String submissionId,
  );
  Future<void> publish({
    required String title,
    required String passage,
    required int grade,
    required String difficulty,
    required List<ReadingQuestion> questions,
    required List<int> keys,
    required List<String> explanations,
    Map<String, String> vocabulary = const {},
  });
}

/// The immutable answers were accepted, but a teacher has not graded them yet.
class SubmissionPending implements Exception {
  const SubmissionPending();
}
