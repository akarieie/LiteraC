// Client-SDK tests: never Admin SDK writes for the workflow under test.
const {test,before,after}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const {initializeTestEnvironment,assertSucceeds,assertFails}=require('@firebase/rules-unit-testing');
const {doc,getDoc,setDoc,updateDoc,deleteDoc,writeBatch,serverTimestamp,
  collection,query,where,getDocs,runTransaction}=require('firebase/firestore');
let env;
let seq=0;
const material={teacherId:'teacher',title:'Rainwater',passage:'The class saves rainwater.',grade:7,
  difficulty:'Introductory',language:'English',vocabulary:{rainwater:'Rain collected for use.'},
  questions:[{prompt:'What does the class save?',options:['Rainwater','Paper','Soil'],skill:'Supporting details'}]};
const key={teacherId:'teacher',keys:[0],explanations:['The passage says rainwater.']};
const clients=new Map();
function db(uid) {
  if(!clients.has(uid)) clients.set(uid,uid?env.authenticatedContext(uid).firestore():env.unauthenticatedContext().firestore());
  return clients.get(uid);
}
before(async()=>{
  env=await initializeTestEnvironment({projectId:'demo-reading-circle',firestore:{rules:fs.readFileSync('../firestore.rules','utf8')}});
  await env.withSecurityRulesDisabled(async c=>{
    for(const [uid,role] of [['teacher','teacher'],['alien','teacher'],['student','student'],['other','student']]) {
      await setDoc(doc(c.firestore(),'users',uid),{role,displayName:uid});
    }
  });
});
after(async()=>{await env?.cleanup();});
async function room() {
  const id='room'+(++seq),code='CLASS'+'ABCDEFGHJKLMNPQRSTUVWXYZ'[seq]+'AA';
  const b=writeBatch(db('teacher'));
  b.set(doc(db('teacher'),'classes',id),{teacherId:'teacher',name:'Grade 7',code,students:[],studentNames:{}});
  b.set(doc(db('teacher'),'classCodes',code),{teacherId:'teacher',classId:id});
  await assertSucceeds(b.commit());
  return {id,code};
}
async function enroll(r,uid='student') {
  const d=db(uid),j=doc(d,'joinRequests',r.id+'_'+uid);
  await assertSucceeds(setDoc(j,{classId:r.id,teacherId:'teacher',studentId:uid,name:uid}));
  const teacher=db('teacher'),ref=doc(teacher,'classes',r.id),c=(await getDoc(ref)).data();
  const b=writeBatch(teacher);
  b.update(ref,{students:[...c.students,uid],studentNames:{...c.studentNames,[uid]:uid}});
  b.delete(doc(teacher,'joinRequests',r.id+'_'+uid));
  await assertSucceeds(b.commit());
}
async function publish(m=material,k=key) {
  const id='material'+(++seq),d=db('teacher'),b=writeBatch(d);
  b.set(doc(d,'materials',id),m); b.set(doc(d,'answerKeys',id),k);
  await assertSucceeds(b.commit()); return id;
}
async function assign(r,mid,uid='student') {
  const id=r.id+'_'+mid+'_'+uid;
  await assertSucceeds(setDoc(doc(db('teacher'),'assignments',id),{
    teacherId:'teacher',studentId:uid,classId:r.id,materialId:mid,
    material:(await getDoc(doc(db('teacher'),'materials',mid))).data(),dueAtMs:null}));
  return id;
}
function submission(id,uid='student') {
  return {assignmentId:id,studentId:uid,teacherId:'teacher',answers:[0],status:'pending',createdAt:serverTimestamp()};
}
function result(id,mid) {
  return {assignmentId:id,studentId:'student',teacherId:'teacher',materialId:mid,title:'Rainwater',grade:7,
    difficulty:'Introductory',language:'English',correct:1,total:1,skills:{'Supporting details':[1,1]},
    feedback:['Correct: The passage says rainwater.'],attemptNumber:1,createdAt:serverTimestamp()};
}
test('complete free-tier workflow: enroll, assign, immutable submission, teacher grading, private result',async()=>{
  const r=await room(); await enroll(r); const mid=await publish(),id=await assign(r,mid);
  const student=db('student'),teacher=db('teacher');
  await assertSucceeds(getDoc(doc(student,'classCodes',r.code)));
  await assertSucceeds(getDoc(doc(student,'assignments',id)));
  // Missing records must be readable to permit idempotent transactions.
  await assertSucceeds(getDoc(doc(student,'attempts',id)));
  await assertSucceeds(getDoc(doc(student,'submissions',id)));
  await assertFails(getDoc(doc(student,'answerKeys',mid)));
  await assertFails(getDoc(doc(student,'materials',mid)));
  await assertFails(getDoc(doc(student,'classes',r.id)));
  await assertSucceeds(setDoc(doc(student,'submissions',id),submission(id)));
  await assertFails(updateDoc(doc(student,'submissions',id),{answers:[1]}));
  await assertFails(deleteDoc(doc(student,'submissions',id)));
  await assertFails(setDoc(doc(student,'attempts',id),result(id,mid)));
  await assertFails(getDoc(doc(db('other'),'submissions',id)));
  await assertFails(getDoc(doc(db('alien'),'answerKeys',mid)));
  await assertSucceeds(getDoc(doc(teacher,'answerKeys',mid)));
  await assertFails(setDoc(doc(teacher,'attempts',id),result(id,mid))); // must close pending atomically
  const b=writeBatch(teacher);
  b.set(doc(teacher,'attempts',id),result(id,mid));
  b.update(doc(teacher,'submissions',id),{status:'graded'});
  await assertSucceeds(b.commit());
  assert.equal((await assertSucceeds(getDoc(doc(student,'attempts',id)))).data().correct,1);
  await assertFails(getDoc(doc(student,'answerKeys',mid))); // keys stay hidden after grading too
  await assertFails(updateDoc(doc(teacher,'attempts',id),{correct:0}));
  await assertFails(getDoc(doc(db('other'),'attempts',id)));
  await assertFails(getDoc(doc(db(null),'attempts',id)));
  await assertFails(getDocs(collection(student,'attempts')));
  await assertSucceeds(getDocs(query(collection(student,'attempts'),where('studentId','==','student'))));
  await assertSucceeds(getDocs(query(collection(teacher,'submissions'),where('teacherId','==','teacher'),where('status','==','pending'))));
});
test('students and unprovisioned users cannot create classes, materials, assignments or promote roles',async()=>{
  const r=await room(),mid=await publish();
  for(const uid of ['student','unprovisioned',null]) {
    await assertFails(setDoc(doc(db(uid),'users',uid||'anonymous'),{role:'teacher',displayName:'Intruder'}));
    await assertFails(setDoc(doc(db(uid),'classes','forged'),{teacherId:uid,name:'Forged'}));
    await assertFails(setDoc(doc(db(uid),'materials','forged'),{...material,teacherId:uid}));
    await assertFails(setDoc(doc(db(uid),'assignments',r.id+'_'+mid+'_student'),{teacherId:uid}));
  }
  await assertFails(getDocs(collection(db('student'),'classCodes')));
});
test('join names and ownership cannot be forged; membership requires a request',async()=>{
  const r=await room();
  await assertFails(setDoc(doc(db('student'),'joinRequests',r.id+'_student'),{classId:r.id,teacherId:'teacher',studentId:'student',name:'Forged name'}));
  await assertFails(updateDoc(doc(db('teacher'),'classes',r.id),{students:['student'],studentNames:{student:'student'}}));
  await assertFails(updateDoc(doc(db('alien'),'classes',r.id),{students:['student'],studentNames:{student:'student'}}));
  await enroll(r);
  await assertFails(updateDoc(doc(db('teacher'),'classes',r.id),{studentNames:{student:'Renamed'}}));
});
test('assignments require enrollment, ownership, immutable snapshots and valid due dates',async()=>{
  const r=await room();await enroll(r); const mid=await publish();
  const id=r.id+'_'+mid+'_student';
  const base={teacherId:'teacher',studentId:'student',classId:r.id,materialId:mid,material,dueAtMs:null};
  await assertFails(setDoc(doc(db('teacher'),'assignments',r.id+'_'+mid+'_other'),{...base,studentId:'other'}));
  await assertFails(setDoc(doc(db('alien'),'assignments',id),base));
  await assertFails(setDoc(doc(db('teacher'),'assignments',id),{...base,material:{...material,title:'Forged'}}));
  await assertFails(setDoc(doc(db('teacher'),'assignments',id),{...base,dueAtMs:1}));
  await assertFails(setDoc(doc(db('teacher'),'assignments',id),{...base,dueAtMs:Date.now()+400*86400000}));
  await assertSucceeds(setDoc(doc(db('teacher'),'assignments',id),{...base,dueAtMs:Date.now()+86400000}));
  await assertFails(updateDoc(doc(db('teacher'),'assignments',id),{dueAtMs:null}));
});
test('question and key validation covers all ten positions; publication is atomic and immutable',async()=>{
  const m={...material,questions:Array.from({length:10},()=>material.questions[0])};
  const k={...key,keys:Array(10).fill(0),explanations:Array(10).fill('The passage says rainwater.')};
  const mid=await publish(m,k);
  await assertFails(updateDoc(doc(db('teacher'),'answerKeys',mid),{keys:Array(10).fill(1)}));
  for(const [badM,badK] of [[{...m,grade:11},k],[m,{...k,keys:[...k.keys.slice(0,9),3]}],
    [{...m,questions:[...m.questions.slice(0,9),{...material.questions[0],options:['Only one']}]},k],
    [m,{...k,explanations:[]}],[{...m,questions:[]},k]]) {
    const id='invalid'+(++seq),d=db('teacher'),b=writeBatch(d);
    b.set(doc(d,'materials',id),badM); b.set(doc(d,'answerKeys',id),badK);
    await assertFails(b.commit());
  }
  await assertFails(setDoc(doc(db('teacher'),'materials','missing-key'),material));
});
test('submission validation rejects wrong identity, partial answers, invalid indices, extra fields and forged time',async()=>{
  const r=await room();await enroll(r);const mid=await publish(),id=await assign(r,mid),ref=doc(db('student'),'submissions',id);
  for(const bad of [{answers:[]},{answers:[3]},{answers:[0.5]},{studentId:'other'},
    {teacherId:'alien'},{status:'graded'},{correct:1},{createdAt:new Date(0)}]) {
    await assertFails(setDoc(ref,{...submission(id),...bad}));
  }
  await assertFails(setDoc(doc(db('other'),'submissions',id),submission(id,'other')));
  await assertSucceeds(setDoc(ref,submission(id)));
  await assertFails(setDoc(ref,submission(id))); // a replay cannot overwrite the first answers
});
test('ten-answer submissions and duplicate-safe grading transaction',async()=>{
  const r=await room();await enroll(r);
  const m={...material,questions:Array.from({length:10},()=>material.questions[0])};
  const mid=await publish(m,{...key,keys:Array(10).fill(0),explanations:Array(10).fill('Rainwater.')});
  const id=await assign(r,mid);
  await assertFails(setDoc(doc(db('student'),'submissions',id),{...submission(id),answers:[...Array(9).fill(0),-1]}));
  await assertSucceeds(setDoc(doc(db('student'),'submissions',id),{...submission(id),answers:Array(10).fill(0)}));
  const teacher=db('teacher');
  async function grade() {
    try { await runTransaction(teacher,async tx=>{
      const pending=await tx.get(doc(teacher,'submissions',id));
      const prior=await tx.get(doc(teacher,'attempts',id));
      if(prior.exists()||pending.data().status!=='pending')return;
      tx.set(doc(teacher,'attempts',id),{...result(id,mid),total:10,correct:10,skills:{'Supporting details':[10,10]},feedback:Array(10).fill('Correct')});
      tx.update(doc(teacher,'submissions',id),{status:'graded'});
    }); } catch(error) {
      // A concurrent immutable create can be denied before an SDK retries it.
      const prior=await getDoc(doc(teacher,'attempts',id));
      const pending=await getDoc(doc(teacher,'submissions',id));
      if(!prior.exists() || pending.data().status!=='graded') throw error;
    }
  }
  await Promise.all([grade(),grade()]);
  assert.equal((await getDoc(doc(teacher,'attempts',id))).data().correct,10);
});
test('whole-class batch can assign 100 enrolled students; a 101st approval is denied',async()=>{
  const r=await room(),mid=await publish();
  const students=Array.from({length:100},(_,i)=>'member'+i);
  await env.withSecurityRulesDisabled(async c=>{
    await updateDoc(doc(c.firestore(),'classes',r.id),{students,studentNames:Object.fromEntries(students.map(s=>[s,s]))});
  });
  const teacher=db('teacher'),b=writeBatch(teacher);
  for(const uid of students) {
    b.set(doc(teacher,'assignments',r.id+'_'+mid+'_'+uid),{
      teacherId:'teacher',studentId:uid,classId:r.id,materialId:mid,material,dueAtMs:null});
  }
  await assertSucceeds(b.commit());
  await assertSucceeds(setDoc(doc(db('student'),'joinRequests',r.id+'_student'),{
    classId:r.id,teacherId:'teacher',studentId:'student',name:'student'}));
  await assertFails(updateDoc(doc(teacher,'classes',r.id),{
    students:[...students,'student'],studentNames:{...Object.fromEntries(students.map(s=>[s,s])),student:'student'}}));
});
test('self-registration creates only an own student or teacher profile, never another account or admin role',async()=>{
  for(const role of ['student','teacher']) {
    const uid='new-'+role;
    const d=env.authenticatedContext(uid,{email:uid+'@example.com'}).firestore();
    await assertSucceeds(getDoc(doc(d,'users',uid))); // missing profile is readable for a transaction
    await assertFails(setDoc(doc(d,'users','someone-else'),{displayName:'Wrong owner',role}));
    await assertFails(setDoc(doc(d,'users',uid),{displayName:'Name',role:'admin'}));
    await assertFails(setDoc(doc(d,'users',uid),{displayName:'',role}));
    await assertFails(setDoc(doc(d,'users',uid),{displayName:'x'.repeat(81),role}));
    await assertFails(setDoc(doc(d,'users',uid),{displayName:'Name',role,approved:true}));
    await assertSucceeds(setDoc(doc(d,'users',uid),{displayName:'Name',role}));
    await assertFails(updateDoc(doc(d,'users',uid),{role:role==='student'?'teacher':'student'}));
    await assertFails(deleteDoc(doc(d,'users',uid)));
    await assertFails(getDoc(doc(d,'users','teacher')));
    await assertFails(getDoc(doc(d,'classes','room1')));
    await assertFails(getDocs(collection(d,'users')));
  }
  await assertFails(setDoc(doc(db(null),'users','anonymous'),{displayName:'Name',role:'teacher'}));
});
test('a self-registered teacher can create an own class but cannot read existing teacher records',async()=>{
  const uid='registered-owner',d=env.authenticatedContext(uid,{email:'owner@example.com'}).firestore();
  await assertSucceeds(setDoc(doc(d,'users',uid),{displayName:'New teacher',role:'teacher'}));
  const b=writeBatch(d);
  b.set(doc(d,'classes','registered-room'),{teacherId:uid,name:'Own class',code:'NEWCLASS',students:[],studentNames:{}});
  b.set(doc(d,'classCodes','NEWCLASS'),{teacherId:uid,classId:'registered-room'});
  await assertSucceeds(b.commit());
  await assertSucceeds(getDoc(doc(d,'classes','registered-room')));
  await assertFails(getDoc(doc(d,'classes','room1')));
  await assertFails(getDoc(doc(d,'answerKeys','material2')));
});
test('profile management changes only own display name; roles and other accounts remain protected',async()=>{
  const student=db('student'),teacher=db('teacher');
  await assertSucceeds(updateDoc(doc(student,'users','student'),{displayName:'Updated student'}));
  await assertFails(updateDoc(doc(student,'users','student'),{role:'teacher'}));
  await assertFails(updateDoc(doc(student,'users','student'),{displayName:'Changed',role:'teacher'}));
  await assertFails(updateDoc(doc(student,'users','student'),{displayName:''}));
  await assertFails(updateDoc(doc(student,'users','student'),{displayName:'x'.repeat(81)}));
  await assertFails(updateDoc(doc(student,'users','student'),{email:'injected@example.com'}));
  await assertFails(updateDoc(doc(teacher,'users','student'),{displayName:'Other account'}));
  await assertFails(deleteDoc(doc(student,'users','student')));
});
test('read-aloud mode is optional, constrained and immutable for teachers and students',async()=>{
 await assertSucceeds(updateDoc(doc(db('student'),'users','student'),{displayName:'student'}));
 const r=await room(); await enroll(r);
 for(const mode of [undefined,'practice','assessed',null,'other',true]) {
  const mid=await publish(),id=r.id+'_'+mid+'_student';
  const value={teacherId:'teacher',studentId:'student',classId:r.id,materialId:mid,material,dueAtMs:null,...(mode===undefined?{}:{readAloudMode:mode})};
  const ref=doc(db('teacher'),'assignments',id);
  if(mode===undefined||mode==='practice'||mode==='assessed') {
   await assertSucceeds(setDoc(ref,value));
   await assertFails(updateDoc(ref,{readAloudMode:mode==='practice'?'assessed':'practice'}));
   await assertFails(updateDoc(doc(db('student'),'assignments',id),{readAloudMode:'practice'}));
  }else await assertFails(setDoc(ref,value));
 }
});
