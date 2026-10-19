// Run only against local Firebase emulators; never a production project.
const { test, before, after } = require('node:test');
const assert = require('node:assert/strict');
const { initializeApp, deleteApp } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const project = 'demo-reading-circle';
if (process.env.GCLOUD_PROJECT !== project || !process.env.FIRESTORE_EMULATOR_HOST) {
  throw new Error('Run through firebase emulators:exec with demo-reading-circle.');
}
let app, db, teacher, student, other;
const handlers = require('../lib/index.js');
async function account(name, role) {
  const uid = name + '-' + Date.now();
  await db.doc(`users/${uid}`).set({ role, displayName: name });
  return { uid };
}
async function call(name, who, data) {
  try {
    return await handlers[name].run({ data, auth: who ? { uid: who.uid, token: {} } : undefined });
  } catch (error) {
    throw new Error(String(error.code).replaceAll('-', '_').toUpperCase());
  }
}
before(async () => {
  app = initializeApp({ projectId: project }, 'integration'); db = getFirestore(app);
  teacher = await account('teacher', 'teacher'); student = await account('student', 'student'); other = await account('other', 'student');
});
after(async () => { if (app) await deleteApp(app); await deleteApp(require('firebase-admin/app').getApp()); });
test('class enrollment, assignment, grading, retries and unauthorized submission', async () => {
  await assert.rejects(call('createClass', null, { name: 'Anonymous' }), /UNAUTHENTICATED/);
  const room = await call('createClass', teacher, { name: 'Grade 7 test' });
  await call('requestJoin', student, { code: room.code });
  await call('approveJoin', teacher, { classId: room.id, studentId: student.uid });
  const m = await call('publishMaterial', teacher, {
    title: 'Original test passage', passage: 'A class saves rainwater.', grade: 7, difficulty: 'introductory',
    questions: [{ prompt: 'What does the class save?', options: ['Rainwater', 'Paper', 'Soil'], skill: 'Supporting details' }], keys: [0], explanations: ['The class saves rainwater.']
  });
  await call('assignMaterial', teacher, { materialId: m.id, classId: room.id });
  const assignments = await db.collection('assignments').where('classId', '==', room.id).get();
  assert.equal(assignments.size, 1); const assignmentId = assignments.docs[0].id;
  await assert.rejects(call('submitQuiz', other, { assignmentId, answers: [0], submissionId: 'forbidden' }), /PERMISSION_DENIED/);
  await assert.rejects(call('submitQuiz', student, { assignmentId, answers: [], submissionId: 'incomplete' }), /INVALID_ARGUMENT/);
  const first = await call('submitQuiz', student, { assignmentId, answers: [0], submissionId: 'first' });
  assert.equal(first.correct, 1); assert.equal(first.total, 1);
  const retry = await call('submitQuiz', student, { assignmentId, answers: [2], submissionId: 'retry' });
  assert.equal(first.id, retry.id); assert.equal(retry.correct, 1);
  assert.equal((await db.collection('attempts').where('assignmentId', '==', assignmentId).get()).size, 1);
  await assert.rejects(call('createClass', student, { name: 'Forged class' }), /PERMISSION_DENIED/);
  await assert.rejects(call('publishMaterial', teacher, { title: 'Invalid grade', passage: 'Text', grade: 11, difficulty: 'introductory', questions: [], keys: [], explanations: [] }), /INVALID_ARGUMENT/);
});

test('individual assignments validate membership, ownership, dates, vocabulary and replay', async () => {
  const room = await call('createClass', teacher, { name: 'Targeted practice' });
  for (const s of [student, other]) {
    await call('requestJoin', s, { code: room.code });
    await call('approveJoin', teacher, { classId: room.id, studentId: s.uid });
  }
  const material = await call('publishMaterial', teacher, {
    title: 'Vocabulary practice', passage: 'Evidence supports a claim.', grade: 10, difficulty: 'Introductory',
    vocabulary: { evidence: 'Information supporting a claim.' },
    questions: [{ prompt: 'What supports a claim?', options: ['Evidence', 'A date', 'A guess'], skill: 'Vocabulary' }], keys: [0], explanations: ['The passage identifies evidence.']
  });
  assert.equal((await db.doc(`materials/${material.id}`).get()).data().vocabulary.evidence, 'Information supporting a claim.');
  assert.equal((await db.doc(`classes/${room.id}`).get()).data().studentNames[student.uid], 'student');
  const dueAtMs = Date.now() + 7 * 86400000;
  await call('assignMaterial', teacher, { materialId: material.id, classId: room.id, studentId: student.uid, dueAtMs });
  let tasks = await db.collection('assignments').where('classId', '==', room.id).get();
  assert.equal(tasks.size, 1); assert.equal(tasks.docs[0].data().dueAtMs, dueAtMs);
  await assert.rejects(call('assignMaterial', teacher, { materialId: material.id, classId: room.id, studentId: student.uid, dueAtMs }), /ALREADY_EXISTS/);
  await assert.rejects(call('assignMaterial', teacher, { materialId: material.id, classId: room.id, studentId: teacher.uid }), /FAILED_PRECONDITION/);
  await assert.rejects(call('assignMaterial', teacher, { materialId: material.id, classId: room.id, dueAtMs: 1 }), /INVALID_ARGUMENT/);
  const alien = await account('another-teacher', 'teacher');
  await assert.rejects(call('assignMaterial', alien, { materialId: material.id, classId: room.id }), /PERMISSION_DENIED/);
  const whole = await call('assignMaterial', teacher, { materialId: material.id, classId: room.id });
  assert.equal(whole.assigned, 1); assert.equal(whole.skipped, 1);
  tasks = await db.collection('assignments').where('classId', '==', room.id).get(); assert.equal(tasks.size, 2);
  await assert.rejects(call('publishMaterial', teacher, {
    title: 'Invalid words', passage: 'Text', grade: 7, difficulty: 'Introductory', vocabulary: { word: 42 },
    questions: [{ prompt: 'Which?', options: ['A', 'B', 'C'], skill: 'Inference' }], keys: [0], explanations: ['A.']
  }), /INVALID_ARGUMENT/);
});
