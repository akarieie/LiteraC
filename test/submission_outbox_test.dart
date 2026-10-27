import 'dart:async';
import 'package:reading_practice/domain.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/local_work.dart';
import 'package:reading_practice/submission_outbox.dart';
import 'offline_library_test.dart' show download;

class FailingStore extends MemoryWorkStore {
  bool fail = false;
  @override
  Future<void> write(
    String scope,
    String kind,
    String id,
    Map<String, dynamic> value,
  ) {
    if (fail) throw StateError('disk full');
    return super.write(scope, kind, id, value);
  }
}

void main() {
  test(
    'manual sync refreshes accepted receipt to later teacher result',
    () async {
      final t = download().task;
      var graded = false;
      final result = ReadingResult(
        id: 'r',
        assignmentId: t.id,
        studentId: t.studentId,
        title: t.material.title,
        correct: 1,
        total: 1,
        skills: const {
          'Main idea': [1, 1],
        },
        feedback: const ['Correct'],
        attemptNumber: 1,
        createdAt: DateTime.utc(2026),
        materialId: t.material.id,
      );
      final box = SubmissionOutbox(
        session: MemoryWorkStore().forAccount('["project","student"]'),
        isActive: () => true,
        send: (_) async => SendReceipt(result: graded ? result : null),
      );
      await box.enqueue(t, [0], 'one');
      await box.sync();
      graded = true;
      await box.sync(manual: true);
      expect((await box.read(t.id))!.status, 'graded');
      box.dispose();
    },
  );
  test(
    'failed manual grading refresh preserves previously accepted receipt',
    () async {
      var unavailable = false;
      final box = SubmissionOutbox(
        session: MemoryWorkStore().forAccount('["project","student"]'),
        isActive: () => true,
        send: (_) async {
          if (unavailable) throw const SendFailure('permission-denied');
          return const SendReceipt();
        },
      );
      await box.enqueue(download().task, [0], 'one');
      await box.sync();
      unavailable = true;
      final before = (await box.read('assignment'))!.receivedAt;
      await box.sync(manual: true);
      final saved = (await box.read('assignment'))!;
      expect(saved.status, 'accepted');
      expect(saved.receivedAt, before);
      expect(saved.detail, contains('previous receipt'));
      box.dispose();
    },
  );
  test(
    'manual sync retries authentication block without retrying permission blocks',
    () async {
      var code = 'unauthenticated';
      final box = SubmissionOutbox(
        session: MemoryWorkStore().forAccount('["project","student"]'),
        isActive: () => true,
        send: (_) async {
          if (code.isNotEmpty) throw SendFailure(code);
          return const SendReceipt();
        },
      );
      await box.enqueue(download().task, [0], 'one');
      await box.sync();
      code = '';
      await box.sync(manual: true);
      expect((await box.read('assignment'))!.status, 'accepted');
      await box.enqueue(download(id: 'denied').task, [0], 'two');
      code = 'permission-denied';
      await box.sync();
      code = '';
      await box.sync(manual: true);
      expect((await box.read('denied'))!.status, 'blocked');
      box.dispose();
    },
  );
  test('restored account session retries authentication block once', () async {
    final session = MemoryWorkStore().forAccount('["project","student"]');
    final first = SubmissionOutbox(
      session: session,
      isActive: () => true,
      send: (_) async => throw const SendFailure('unauthenticated'),
    );
    await first.enqueue(download().task, [0], 'one');
    await first.sync();
    first.dispose();
    final restored = SubmissionOutbox(
      session: session,
      isActive: () => true,
      send: (_) async => const SendReceipt(),
    );
    restored.start();
    await restored.sync();
    expect((await restored.read('assignment'))!.status, 'accepted');
    restored.dispose();
  });

  test('timed out send does not overlap the next queued assignment', () async {
    final pending = Completer<SendReceipt>();
    var calls = 0;
    final box = SubmissionOutbox(
      session: MemoryWorkStore().forAccount('["project","student"]'),
      isActive: () => true,
      requestTimeout: const Duration(milliseconds: 5),
      send: (_) {
        calls++;
        return pending.future;
      },
    );
    await box.enqueue(download().task, [0], 'one');
    await box.enqueue(download(id: 'next').task, [0], 'two');
    await box.sync();
    expect(calls, 1);
    pending.complete(const SendReceipt());
    await Future<void>.delayed(Duration.zero);
    box.dispose();
  });

  test(
    'quota failure waits for manual sync instead of automatic retry',
    () async {
      var calls = 0;
      final box = SubmissionOutbox(
        session: MemoryWorkStore().forAccount('["project","student"]'),
        isActive: () => true,
        send: (_) async {
          calls++;
          if (calls == 1) throw const SendFailure('resource-exhausted');
          return const SendReceipt();
        },
      );
      await box.enqueue(download().task, [0], 'one');
      await box.sync();
      await box.sync();
      expect(calls, 1);
      await box.sync(manual: true);
      expect((await box.read('assignment'))!.status, 'accepted');
      box.dispose();
    },
  );

  test('graded receipt is a readable submitted bundle', () async {
    final t = download().task;
    final result = ReadingResult(
      id: 'r',
      assignmentId: t.id,
      studentId: t.studentId,
      title: t.material.title,
      correct: 1,
      total: 1,
      skills: const {
        'Main idea': [1, 1],
      },
      feedback: const ['Correct'],
      attemptNumber: 1,
      createdAt: DateTime.utc(2026),
      materialId: t.material.id,
    );
    final box = SubmissionOutbox(
      session: MemoryWorkStore().forAccount('["project","student"]'),
      isActive: () => true,
      send: (_) async => SendReceipt(result: result),
    );
    await box.enqueue(t, [0], 'one');
    await box.sync();
    final saved = await box.read(t.id);
    expect(saved!.status, 'graded');
    expect(saved.bundle.task.submitted, true);
    expect(saved.bundle.result!.correct, 1);
    box.dispose();
  });

  test(
    'timeout does not start a second request before the first finishes',
    () async {
      final pending = Completer<SendReceipt>();
      var calls = 0;
      final box = SubmissionOutbox(
        session: MemoryWorkStore().forAccount('["project","student"]'),
        isActive: () => true,
        requestTimeout: const Duration(milliseconds: 5),
        send: (_) {
          calls++;
          return pending.future;
        },
      );
      await box.enqueue(download().task, [0], 'one');
      await box.sync();
      expect((await box.entries()).single.status, 'waiting');
      await box.sync(manual: true);
      expect(calls, 1);
      pending.complete(const SendReceipt());
      await Future<void>.delayed(Duration.zero);
      await box.sync(manual: true);
      expect((await box.entries()).single.status, 'accepted');
      box.dispose();
    },
  );
  testWidgets('foreground timer retries and pausing prevents automatic sends', (
    tester,
  ) async {
    var calls = 0;
    var now = DateTime(2026);
    final box = SubmissionOutbox(
      session: MemoryWorkStore().forAccount('["project","student"]'),
      isActive: () => true,
      clock: () => now,
      send: (_) async {
        calls++;
        throw const SendFailure('unavailable');
      },
    );
    await box.enqueue(download().task, [0], 'one');
    box.start();
    await tester.pump();
    expect(calls, 1);
    now = now.add(const Duration(seconds: 60));
    await tester.pump(const Duration(seconds: 30));
    expect(calls, 2);
    box.pause();
    await tester.pump(const Duration(seconds: 60));
    expect(calls, 2);
    now = now.add(const Duration(seconds: 60));
    box.start();
    await tester.pump();
    expect(calls, 3);
    box.dispose();
  });
  test(
    'corrupt entry does not block healthy work and cleanup cannot undo receipt',
    () async {
      final session = MemoryWorkStore().forAccount('["project","student"]');
      await session.write('outbox', 'bad', {'unreadable': true});
      final box = SubmissionOutbox(
        session: session,
        isActive: () => true,
        send: (_) async => const SendReceipt(),
        onReceipt: (_, _) async => throw StateError('cleanup failed'),
      );
      await box.enqueue(download().task, [0], 'one');
      await box.sync();
      expect((await box.read('assignment'))!.status, 'accepted');
      expect(await session.read('outbox', 'bad'), {'unreadable': true});
      expect(box.storageError, isNotNull);
      box.dispose();
    },
  );

  test(
    'enqueue freezes first answers and survives coordinator restart',
    () async {
      final store = MemoryWorkStore().forAccount('["project","student"]');
      SubmissionOutbox make() => SubmissionOutbox(
        session: store,
        isActive: () => true,
        send: (_) async => const SendReceipt(),
      );
      final box = make();
      await box.enqueue(download().task, [0], 'first');
      await box.enqueue(download().task, [1], 'second');
      final reopened = make();
      final item = (await reopened.entries()).single;
      expect(item.answers, [0]);
      expect(item.localId, 'first');
      box.dispose();
      reopened.dispose();
    },
  );
  test(
    'local save failure reports failure without calling transport',
    () async {
      final store = FailingStore()..fail = true;
      var calls = 0;
      final box = SubmissionOutbox(
        session: store.forAccount('["project","student"]'),
        isActive: () => true,
        send: (_) async {
          calls++;
          return const SendReceipt();
        },
      );
      await expectLater(
        box.enqueue(download().task, [0], 'id'),
        throwsStateError,
      );
      expect(calls, 0);
      box.dispose();
    },
  );
  test(
    'network failure delays retry and manual retry obtains durable receipt',
    () async {
      var calls = 0;
      var now = DateTime.utc(2026);
      final box = SubmissionOutbox(
        session: MemoryWorkStore().forAccount('["project","student"]'),
        isActive: () => true,
        clock: () => now,
        send: (_) async {
          calls++;
          if (calls == 1) throw const SendFailure('unavailable');
          return const SendReceipt();
        },
      );
      await box.enqueue(download().task, [0], 'id');
      await box.sync();
      expect((await box.entries()).single.status, 'waiting');
      await box.sync();
      expect(calls, 1);
      await box.sync(manual: true);
      expect(calls, 2);
      expect((await box.entries()).single.status, 'accepted');
      await box.sync();
      expect(calls, 2);
      box.dispose();
    },
  );
  test(
    'concurrent drains send once and account change prevents receipt update',
    () async {
      var active = true, calls = 0;
      final done = Completer<SendReceipt>();
      final box = SubmissionOutbox(
        session: MemoryWorkStore().forAccount('["project","student"]'),
        isActive: () => active,
        send: (_) {
          calls++;
          return done.future;
        },
      );
      await box.enqueue(download().task, [0], 'id');
      final a = box.sync();
      await Future<void>.delayed(Duration.zero);
      final b = box.sync(manual: true);
      await Future<void>.delayed(Duration.zero);
      expect(calls, 1);
      active = false;
      done.complete(const SendReceipt());
      await Future.wait([a, b]);
      active = true;
      expect((await box.entries()).single.status, 'waiting');
      box.dispose();
    },
  );
  test(
    'blocked item preserves answers and only explicit recheck retries',
    () async {
      var calls = 0;
      final box = SubmissionOutbox(
        session: MemoryWorkStore().forAccount('["project","student"]'),
        isActive: () => true,
        send: (_) async {
          calls++;
          throw const SendFailure('conflict');
        },
      );
      await box.enqueue(download().task, [0], 'id');
      await box.sync();
      await box.sync(manual: true);
      expect(calls, 1);
      expect((await box.entries()).single.answers, [0]);
      await box.sync(manual: true, recheck: true);
      expect(calls, 2);
      box.dispose();
    },
  );
  test(
    'receipt disk failure retains queued answers for reconciliation',
    () async {
      final store = FailingStore();
      var failReceipt = true;
      final box = SubmissionOutbox(
        session: store.forAccount('["project","student"]'),
        isActive: () => true,
        send: (_) async {
          store.fail = failReceipt;
          return const SendReceipt();
        },
      );
      await box.enqueue(download().task, [0], 'id');
      await box.sync();
      store.fail = false;
      expect((await box.entries()).single.status, 'waiting');
      failReceipt = false;
      await box.sync(manual: true);
      expect((await box.entries()).single.status, 'accepted');
      box.dispose();
    },
  );
}
