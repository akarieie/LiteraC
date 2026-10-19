import { initializeApp } from 'firebase-admin/app';
import { getFirestore, FieldValue } from 'firebase-admin/firestore';
import { onCall, HttpsError, CallableRequest } from 'firebase-functions/v2/https';
import { randomBytes } from 'node:crypto';
import { grade, validateQuestions } from './grading';
initializeApp();
const db = getFirestore();
const call = (fn: (r: CallableRequest) => Promise<unknown>) => onCall({ maxInstances: 10 }, fn);
function text(v: unknown, max = 200): string {
  if (typeof v !== 'string' || !v.trim() || v.length > max) throw new HttpsError('invalid-argument', 'Invalid text.');
  return v.trim();
}
function id(v: unknown): string {
  const s = text(v, 150);
  if (!/^[a-zA-Z0-9_-]+$/.test(s)) throw new HttpsError('invalid-argument', 'Invalid ID.');
  return s;
}
async function user(r: CallableRequest, role: string) {
  if (!r.auth) throw new HttpsError('unauthenticated', 'Sign in.');
  const snap = await db.doc(`users/${r.auth.uid}`).get();
  if (snap.data()?.role !== role) throw new HttpsError('permission-denied', 'Role not permitted.');
  return { uid: r.auth.uid, name: snap.data()!.displayName };
}
export const createClass = call(async (r) => {
  const u = await user(r, 'teacher'), name = text(r.data.name);
  const ref = db.collection('classes').doc(), code = randomBytes(6).toString('hex').toUpperCase();
  const batch = db.batch();
  batch.create(ref, { teacherId: u.uid, name, code, students: [], studentNames: {} });
  batch.create(db.doc(`classCodes/${code}`), { classId: ref.id });
  await batch.commit(); return { id: ref.id, code };
});
export const requestJoin = call(async (r) => {
  const u = await user(r, 'student'), code = text(r.data.code, 30).toUpperCase();
  const lookup = await db.doc(`classCodes/${id(code)}`).get();
  if (!lookup.exists) throw new HttpsError('not-found', 'Class not found.');
  const classId = lookup.data()!.classId;
  await db.runTransaction(async (tx) => {
    const c = await tx.get(db.doc(`classes/${classId}`));
    if (!c.exists) throw new HttpsError('not-found', 'Class not found.');
    if (c.data()!.students.includes(u.uid)) throw new HttpsError('already-exists', 'Already enrolled.');
    tx.set(db.doc(`joinRequests/${classId}_${u.uid}`), { classId, studentId: u.uid, teacherId: c.data()!.teacherId, name: u.name });
  }); return { requested: true };
});
export const approveJoin = call(async (r) => {
  const u = await user(r, 'teacher'), classId = id(r.data.classId), studentId = id(r.data.studentId);
  await db.runTransaction(async (tx) => {
    const ref = db.doc(`classes/${classId}`), req = db.doc(`joinRequests/${classId}_${studentId}`);
    const c = await tx.get(ref), pending = await tx.get(req);
    if (!c.exists || c.data()!.teacherId !== u.uid || !pending.exists || pending.data()!.teacherId !== u.uid) {
      throw new HttpsError('permission-denied', 'Request not permitted.');
    }
    if (c.data()!.students.length >= 100) throw new HttpsError('resource-exhausted', 'Pilot class limit: 100 students.');
    tx.update(ref, { students: FieldValue.arrayUnion(studentId), [`studentNames.${studentId}`]: pending.data()!.name }); tx.delete(req);
  }); return { approved: true };
});
export const publishMaterial = call(async (r) => {
  const u = await user(r, 'teacher');
  const title = text(r.data.title), passage = text(r.data.passage, 20000), difficulty = text(r.data.difficulty);
  if (!Number.isInteger(r.data.grade) || r.data.grade < 7 || r.data.grade > 10) throw new HttpsError('invalid-argument', 'Grades 7–10 only.');
  let questions;
  try { questions = validateQuestions(r.data.questions); grade(questions, r.data.keys, r.data.keys); }
  catch { throw new HttpsError('invalid-argument', 'Invalid questions or keys.'); }
  if (!Array.isArray(r.data.explanations) || r.data.explanations.length !== questions.length) throw new HttpsError('invalid-argument', 'Provide explanations.');
  const explanations = r.data.explanations.map((e: unknown) => text(e, 2000));
  const rawVocabulary = r.data.vocabulary ?? {};
  if (!rawVocabulary || typeof rawVocabulary !== 'object' || Array.isArray(rawVocabulary) || Object.keys(rawVocabulary).length > 20) {
    throw new HttpsError('invalid-argument', 'Use up to 20 vocabulary words.');
  }
  const vocabulary = Object.fromEntries(Object.entries(rawVocabulary).map(([word, meaning]) => [text(word, 80), text(meaning, 500)]));
  const ref = db.collection('materials').doc();
  const batch = db.batch();
  batch.create(ref, { teacherId: u.uid, title, passage, grade: r.data.grade, language: 'English', difficulty, questions, vocabulary, version: 1 });
  batch.create(db.doc(`answerKeys/${ref.id}`), { teacherId: u.uid, keys: r.data.keys, explanations });
  await batch.commit(); return { id: ref.id };
});
export const assignMaterial = call(async (r) => {
  const u = await user(r, 'teacher'), materialId = id(r.data.materialId), classId = id(r.data.classId);
  const selectedStudent = r.data.studentId == null ? null : id(r.data.studentId);
  const dueAtMs = r.data.dueAtMs ?? null;
  if (dueAtMs !== null && (!Number.isSafeInteger(dueAtMs) || dueAtMs <= Date.now() || dueAtMs > Date.now() + 366 * 86400000)) {
    throw new HttpsError('invalid-argument', 'Choose a future due date within one year.');
  }
  return db.runTransaction(async (tx) => {
    const c = await tx.get(db.doc(`classes/${classId}`));
    const material = await tx.get(db.doc(`materials/${materialId}`));
    if (!c.exists || c.data()!.teacherId !== u.uid || !material.exists || material.data()!.teacherId !== u.uid) {
      throw new HttpsError('permission-denied', 'Class or material not permitted.');
    }
    const enrolled: string[] = c.data()!.students;
    const students = selectedStudent === null ? enrolled : [selectedStudent];
    if (!students.length || students.length > 100 || students.some(s => !enrolled.includes(s))) {
      throw new HttpsError('failed-precondition', 'Choose enrolled students in this class.');
    }
    const refs = students.map(studentId => db.doc(`assignments/${classId}_${materialId}_${studentId}`));
    const existing = await tx.getAll(...refs);
    let assigned = 0;
    existing.forEach((snapshot, i) => {
      if (snapshot.exists) return;
      tx.create(refs[i], { teacherId: u.uid, studentId: students[i], classId, materialId, material: material.data(), dueAtMs });
      assigned++;
    });
    if (!assigned) throw new HttpsError('already-exists', 'This material is already assigned to the selected students.');
    return { assigned, skipped: students.length - assigned };
  });
});
export const submitQuiz = call(async (r) => {
  const u = await user(r, 'student'), assignmentId = id(r.data.assignmentId), submissionId = id(r.data.submissionId);
  // One first attempt per student assignment. All retries resolve to this record.
  const resultRef = db.doc(`attempts/${assignmentId}_${u.uid}`);
  return db.runTransaction(async (tx) => {
    const a = await tx.get(db.doc(`assignments/${assignmentId}`));
    if (!a.exists || a.data()!.studentId !== u.uid) throw new HttpsError('permission-denied', 'Assignment not permitted.');
    const assignment = a.data()!;
    const c = await tx.get(db.doc(`classes/${assignment.classId}`));
    if (!c.exists || !c.data()!.students.includes(u.uid)) throw new HttpsError('permission-denied', 'Class membership required.');
    const existing = await tx.get(resultRef);
    if (existing.exists) return { id: existing.id, ...existing.data() };
    const key = await tx.get(db.doc(`answerKeys/${assignment.materialId}`));
    if (!key.exists) throw new HttpsError('failed-precondition', 'Answer key unavailable.');
    let score;
    try { score = grade(assignment.material.questions, key.data()!.keys, r.data.answers); }
    catch { throw new HttpsError('invalid-argument', 'Invalid answers.'); }
    const result = {
      ...score, assignmentId, studentId: u.uid, teacherId: assignment.teacherId,
      title: assignment.material.title, materialId: assignment.materialId, grade: assignment.material.grade,
      difficulty: assignment.material.difficulty, language: assignment.material.language,
      feedback: key.data()!.explanations, attemptNumber: 1, createdAtMs: Date.now(), submissionId
    };
    tx.create(resultRef, result); return { id: resultRef.id, ...result };
  });
});
