import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/auth.dart';
import 'package:reading_practice/demo_repository.dart';
import 'package:reading_practice/design.dart';
import 'package:reading_practice/domain.dart';
import 'package:reading_practice/home_screen.dart';

class _TrackingRepository extends DemoRepository {
  static const first = ReadingMaterial(
    id: 'first',
    title: 'Garden reading',
    passage: 'A school garden.',
    grade: 7,
    difficulty: 'Introductory',
    questions: [],
  );
  static const second = ReadingMaterial(
    id: 'second',
    title: 'Library reading',
    passage: 'A school library.',
    grade: 7,
    difficulty: 'Introductory',
    questions: [],
  );
  static const classroom = ClassRoom(
    'class-1',
    'Grade 7 class',
    'READ1234',
    ['alex', 'sam', 'taylor', 'casey'],
    studentNames: {
      'alex': 'Alex',
      'sam': 'Sam',
      'taylor': 'Taylor',
      'casey': 'Casey',
    },
  );

  bool gradedSam = false;
  bool renamedSam = false;

  @override
  Future<List<ClassRoom>> classes() async => [
    if (renamedSam)
      ClassRoom(
        classroom.id,
        classroom.name,
        classroom.code,
        classroom.students,
        studentNames: {...classroom.studentNames, 'sam': 'Samuel'},
      )
    else
      classroom,
  ];

  @override
  Future<List<ReadingTask>> tasks() async => const [
    ReadingTask('garden-alex', first, 'alex', classId: 'class-1'),
    ReadingTask(
      'garden-sam',
      first,
      'sam',
      classId: 'class-1',
      submitted: true,
    ),
    ReadingTask('garden-taylor', first, 'taylor', classId: 'class-1'),
    ReadingTask('library-casey', second, 'casey', classId: 'class-1'),
    ReadingTask('garden-morgan', first, 'morgan', classId: 'class-2'),
  ];

  @override
  Future<List<ReadingResult>> results({bool gradePending = true}) async => [
    _result('garden-taylor', 'taylor'),
    _result('garden-alex', 'someone-else'),
    if (gradedSam) _result('garden-sam', 'sam'),
  ];

  ReadingResult _result(String task, String student) => ReadingResult(
    id: 'result-$task',
    assignmentId: task,
    studentId: student,
    title: first.title,
    correct: 1,
    total: 1,
    skills: const {},
    feedback: const [],
    attemptNumber: 1,
    createdAt: DateTime(2026),
  );
}

void main() {
  testWidgets(
    'teacher tracks and refreshes students for one class assignment',
    (tester) async {
      final repository = _TrackingRepository();
      final teacher = await repository.signIn(
        DemoAccounts.teacherEmail,
        DemoAccounts.password,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: readingTheme(),
          home: HomeScreen(repository: repository, user: teacher),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Grade 7 class'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Assignment tracking'));
      await tester.pumpAndSettle();

      Finder row(String student, String status) => find.descendant(
        of: find.widgetWithText(ListTile, student),
        matching: find.text(status),
      );

      expect(row('Alex', 'Not submitted'), findsOneWidget);
      expect(row('Sam', 'Awaiting grading'), findsOneWidget);
      expect(row('Taylor', 'Graded'), findsOneWidget);
      expect(find.text('Casey'), findsNothing);
      expect(find.text('morgan'), findsNothing);

      repository.gradedSam = true;
      repository.renamedSam = true;
      await tester.tap(find.byTooltip('Refresh assignments'));
      await tester.pumpAndSettle();
      expect(row('Samuel', 'Graded'), findsOneWidget);

      await tester.tap(find.text('Garden reading'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Library reading').last);
      await tester.pumpAndSettle();
      expect(row('Casey', 'Not submitted'), findsOneWidget);
      expect(find.text('Alex'), findsNothing);
    },
  );
}
