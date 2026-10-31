import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/local_work.dart';
import 'package:reading_practice/work_models.dart';
import 'package:reading_practice/domain.dart';

ReadingTask sample({String prompt = 'Question?'}) => ReadingTask(
  'task',
  ReadingMaterial(
    id: 'm',
    title: 'T',
    passage: 'Passage',
    grade: 7,
    difficulty: 'Introductory',
    questions: [
      ReadingQuestion(prompt, ['A', 'B', 'C'], 'Main idea'),
    ],
  ),
  'student',
);
void main() {
  late Directory temp;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('reading-work-test-');
  });
  tearDown(() async {
    await temp.delete(recursive: true);
  });
  FileWorkStore store() => FileWorkStore(directory: () async => temp);
  test(
    'saved work survives a new store instance and is isolated by account/project/kind',
    () async {
      final a = store().forAccount('project:student');
      await a.write('quiz', 'task', {
        'answers': [1],
        'submissionId': 'stable',
      });
      expect(
        (await store()
            .forAccount('project:student')
            .read('quiz', 'task'))!['answers'],
        [1],
      );
      expect(
        await store().forAccount('project:other').read('quiz', 'task'),
        isNull,
      );
      expect(
        await store().forAccount('other-project:student').read('quiz', 'task'),
        isNull,
      );
      expect(await a.read('reading', 'task'), isNull);
      expect(await store().forAccount('project:other').list('quiz'), isEmpty);
    },
  );
  test(
    'ordered writes preserve snapshots and deletion cannot be undone by an earlier save',
    () async {
      final s = store().forAccount('account');
      final data = <String, dynamic>{
        'answers': [0],
      };
      final first = s.write('quiz', '../id', data);
      (data['answers'] as List)[0] = 2;
      final second = s.write('quiz', '../id', {
        'answers': [1],
      });
      await Future.wait([first, second]);
      expect((await s.read('quiz', '../id'))!['answers'], [1]);
      final pending = s.write('quiz', '../id', {
        'answers': [2],
      });
      final deletion = s.remove('quiz', '../id');
      await Future.wait([pending, deletion]);
      expect(await s.read('quiz', '../id'), isNull);
    },
  );
  test(
    'interrupted temporary file is ignored; corrupt committed data is reported and retained',
    () async {
      final s = store().forAccount('account');
      await s.write('material', 'draft', {'title': 'Original'});
      final file = await temp
          .list(recursive: true)
          .where((e) => e is File && e.path.endsWith('.json'))
          .first;
      await File('${file.path}.tmp').writeAsString('{partial');
      expect(
        (await store()
            .forAccount('account')
            .read('material', 'draft'))!['title'],
        'Original',
      );
      expect((await s.list('material')).length, 1);
      await File(file.path).writeAsString('{broken');
      await expectLater(
        s.read('material', 'draft'),
        throwsA(isA<FormatException>()),
      );
      expect(await File(file.path).readAsString(), '{broken');
    },
  );
  test(
    'corrupt material listing fails without exposing an audio report key as a draft',
    () async {
      final session = store().forAccount('teacher');
      await session.write('material', 'draft', {'title': 'Original'});
      final file = await temp
          .list(recursive: true)
          .where((e) => e is File && e.path.endsWith('.json'))
          .cast<File>()
          .single;
      await file.writeAsString('{broken');
      await expectLater(session.list('material'), throwsFormatException);
      expect(await file.readAsString(), '{broken');
      await session.write('material', 'draft', {'title': 'Recovered'});
      final drafts = await session.list('material');
      expect(drafts.single.id, 'draft');
      expect(drafts.single.value['title'], 'Recovered');
      await session.remove('material', drafts.single.id);
      expect(await session.list('material'), isEmpty);
    },
  );
  test('an I/O failure does not poison later save operations', () async {
    var fail = true;
    final backend = FileWorkStore(
      directory: () async {
        if (fail) {
          fail = false;
          throw const FileSystemException('blocked');
        }
        return temp;
      },
    );
    final s = backend.forAccount('account');
    await expectLater(
      s.write('quiz', 'task', {'answer': 0}),
      throwsA(isA<FileSystemException>()),
    );
    await s.write('quiz', 'task', {'answer': 1});
    expect((await s.read('quiz', 'task'))!['answer'], 1);
  });
  test(
    'quiz recovery validates exact content, answers and stable submission id',
    () {
      final task = sample(), data = QuizWork([2], 'stable-id').toMap(sample());
      expect(QuizWork.restore(data, task)!.submissionId, 'stable-id');
      expect(
        QuizWork.restore(data, sample(prompt: 'Changed question')),
        isNull,
      );
      expect(
        () => QuizWork.restore({
          ...data,
          'answers': [-2],
        }, task),
        throwsFormatException,
      );
      expect(
        () => QuizWork.restore({
          ...data,
          'answers': [3],
        }, task),
        throwsFormatException,
      );
      expect(
        () => QuizWork.restore({...data, 'answers': []}, task),
        throwsFormatException,
      );
    },
  );
  test(
    'reading recovery validates font/offset; material drafts allow incomplete but structurally valid work',
    () {
      final task = sample(), data = const ReadingWork(420, 24).toMap(sample());
      expect(ReadingWork.restore(data, task)!.position, 420);
      expect(
        () => ReadingWork.restore({...data, 'textSize': 99}, task),
        throwsFormatException,
      );
      final draft = {
        'title': '',
        'passage': '',
        'vocabulary': '',
        'grade': 10,
        'difficulty': 'Developing',
        'questions': [
          {
            'prompt': '',
            'explanation': '',
            'options': ['', '', ''],
            'skill': 'Inference',
            'key': 2,
          },
        ],
      };
      expect(restoreMaterialDraft(draft).single['key'], 2);
      expect(
        () => restoreMaterialDraft({...draft, 'questions': []}),
        throwsFormatException,
      );
    },
  );
}
