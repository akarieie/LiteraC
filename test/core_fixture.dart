import 'package:reading_practice/auth.dart';
import 'package:reading_practice/demo_repository.dart';
import 'package:reading_practice/domain.dart';

// Generates sample evidence by actually completing quizzes. No real records.
Future<DemoRepository> makeProgressDemo() async {
  final repo = DemoRepository();
  await repo.signIn(DemoAccounts.studentEmail, DemoAccounts.password);
  await repo.submit((await repo.tasks()).first, [
    1,
    0,
    0,
    1,
    2,
  ], 'garden-result');
  for (var i = 0; i < 4; i++) {
    await repo.signOut();
    await repo.signIn(DemoAccounts.teacherEmail, DemoAccounts.password);
    await repo.publish(
      title: i == 3
          ? 'Inference: one more step'
          : 'Inference practice ${i + 1}',
      passage:
          'Sam brought an umbrella after seeing dark clouds. Later, Sam shared it with a classmate when the rain began.',
      grade: 7,
      difficulty: 'Introductory',
      questions: const [
        ReadingQuestion('Why did Sam bring an umbrella?', [
          'Sam expected rain.',
          'Sam wanted sunshine.',
          'Sam forgot a bag.',
        ], 'Inference'),
        ReadingQuestion('What does sharing suggest?', [
          'Sam wanted to help.',
          'Sam disliked the classmate.',
          'Sam wanted the rain to stop.',
        ], 'Inference'),
      ],
      keys: [0, 0],
      explanations: [
        'Dark clouds suggest possible rain.',
        'Sharing shelter suggests helpfulness.',
      ],
      vocabulary: const {
        'suggest': 'To point toward an idea without stating it directly.',
      },
    );
    if (i == 3) break;
    final material = (await repo.materials()).last;
    await repo.assign(material.id, 'class-demo', studentId: 'student-demo');
    await repo.signOut();
    await repo.signIn(DemoAccounts.studentEmail, DemoAccounts.password);
    await repo.submit((await repo.tasks()).last, [1, 1], 'inference-result-$i');
  }
  return repo;
}
