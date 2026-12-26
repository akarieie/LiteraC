const { test } = require('node:test');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const { initializeTestEnvironment, assertSucceeds, assertFails } = require('@firebase/rules-unit-testing');
const { doc, writeBatch, setDoc, serverTimestamp } = require('firebase/firestore');

test('publish and submit up to fifty questions with validated final entries', async () => {
  const env = await initializeTestEnvironment({
    projectId: 'demo-quiz-count',
    firestore: { rules: readFileSync(join(__dirname, '../firestore.rules'), 'utf8') },
  });
  try {
    await env.withSecurityRulesDisabled(async context => {
      const db = context.firestore();
      await setDoc(doc(db, 'users/t'), { role: 'teacher' });
      await setDoc(doc(db, 'users/s'), { role: 'student' });
    });
    const teacher = env.authenticatedContext('t').firestore();
    const student = env.authenticatedContext('s').firestore();
    function publish(id, count, fault) {
      const batch = writeBatch(teacher);
      const questions = Array.from({ length: count }, (_, i) => ({
        prompt: 'Question ' + i, options: ['A', 'B', 'C'], skill: 'Inference',
      }));
      const keys = Array(count).fill(1);
      if (fault === 'question') questions[count - 1].options.pop();
      if (fault === 'key') keys[count - 1] = 3;
      batch.set(doc(teacher, 'materials', id), {
        teacherId: 't', grade: 7, title: 'Title', passage: 'Passage',
        vocabulary: {}, language: 'English', difficulty: 'Developing', questions,
      });
      batch.set(doc(teacher, 'answerKeys', id), {
        teacherId: 't', keys, explanations: Array(count).fill('Evidence'),
      });
      for (let offset = 10; offset < count && offset < 50; offset += 10) {
        if (fault !== 'missing') {
          batch.set(doc(teacher, 'materials', id, 'checks', 'p' + offset), { offset });
        }
      }
      return batch.commit();
    }
    for (const count of [1, 10, 11, 20, 49, 50]) {
      await assertSucceeds(publish('quiz' + count, count));
    }
    await assertFails(publish('tooLong', 51));
    for (const fault of ['question', 'key', 'missing']) {
      await assertFails(publish(fault, 50, fault));
    }
    await env.withSecurityRulesDisabled(async context => {
      await setDoc(doc(context.firestore(), 'assignments/a'), {
        studentId: 's', teacherId: 't', material: { questions: Array(50).fill({}) },
      });
    });
    const submit = answers => setDoc(doc(student, 'submissions/a'), {
      assignmentId: 'a', teacherId: 't', studentId: 's', status: 'pending',
      createdAt: serverTimestamp(), answers,
    });
    await assertFails(submit([...Array(49).fill(0), 3]));
    await assertFails(submit(Array(49).fill(1)));
    await assertSucceeds(submit(Array(50).fill(2)));
  } finally {
    await env.cleanup();
  }
});
