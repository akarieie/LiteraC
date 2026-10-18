// Run only against local Firebase emulators; never a production project.
const {test,before,after}=require('node:test');
const assert=require('node:assert/strict');
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getFirestore}=require('firebase-admin/firestore');
const project='demo-reading-circle';
if(process.env.GCLOUD_PROJECT!==project || !process.env.FIRESTORE_EMULATOR_HOST) {
  throw new Error('Run through firebase emulators:exec with demo-reading-circle.');
}
let app,db,teacher,student,other;
const handlers=require('../lib/index.js');
async function account(name,role) {
  const uid=name+'-'+Date.now();
  await db.doc(`users/${uid}`).set({role,displayName:name});
  return {uid};
}
async function call(name,who,data) {
  try {
    return await handlers[name].run({data,auth:who ? {uid:who.uid,token:{}} : undefined});
  } catch(error) {
    throw new Error(String(error.code).replaceAll('-','_').toUpperCase());
  }
}
before(async()=>{
  app=initializeApp({projectId:project},'integration');db=getFirestore(app);
  teacher=await account('teacher','teacher');student=await account('student','student');other=await account('other','student');
});
after(async()=>{if(app)await deleteApp(app); await deleteApp(require('firebase-admin/app').getApp());});
test('class enrollment, assignment, grading, retries and unauthorized submission',async()=>{
  await assert.rejects(call('createClass',null,{name:'Anonymous'}),/UNAUTHENTICATED/);
  const room=await call('createClass',teacher,{name:'Grade 7 test'});
  await call('requestJoin',student,{code:room.code});
  await call('approveJoin',teacher,{classId:room.id,studentId:student.uid});
  const m=await call('publishMaterial',teacher,{title:'Original test passage',passage:'A class saves rainwater.',grade:7,difficulty:'introductory',
    questions:[{prompt:'What does the class save?',options:['Rainwater','Paper','Soil'],skill:'Supporting details'}],keys:[0],explanations:['The class saves rainwater.']});
  await call('assignMaterial',teacher,{materialId:m.id,classId:room.id});
  const assignments=await db.collection('assignments').where('classId','==',room.id).get();
  assert.equal(assignments.size,1);const assignmentId=assignments.docs[0].id;
  await assert.rejects(call('submitQuiz',other,{assignmentId,answers:[0],submissionId:'forbidden'}),/PERMISSION_DENIED/);
  await assert.rejects(call('submitQuiz',student,{assignmentId,answers:[],submissionId:'incomplete'}),/INVALID_ARGUMENT/);
  const first=await call('submitQuiz',student,{assignmentId,answers:[0],submissionId:'first'});
  assert.equal(first.correct,1);assert.equal(first.total,1);
  const retry=await call('submitQuiz',student,{assignmentId,answers:[2],submissionId:'retry'});
  assert.equal(first.id,retry.id);assert.equal(retry.correct,1);
  assert.equal((await db.collection('attempts').where('assignmentId','==',assignmentId).get()).size,1);
  await assert.rejects(call('createClass',student,{name:'Forged class'}),/PERMISSION_DENIED/);
  await assert.rejects(call('publishMaterial',teacher,{title:'Invalid grade',passage:'Text',grade:11,difficulty:'introductory',questions:[],keys:[],explanations:[]}),/INVALID_ARGUMENT/);
});
