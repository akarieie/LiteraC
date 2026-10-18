const {test,before,after}=require('node:test');
const {initializeTestEnvironment,assertSucceeds,assertFails}=require('@firebase/rules-unit-testing');
const {doc,getDoc,setDoc,collection,query,where,getDocs}=require('firebase/firestore');
const fs=require('node:fs');
let env;
before(async()=>{
  env=await initializeTestEnvironment({projectId:'demo-reading-circle',firestore:{rules:fs.readFileSync('../firestore.rules','utf8')}});
  await env.withSecurityRulesDisabled(async c=>{
    const db=c.firestore();
    await setDoc(doc(db,'users/student'),{role:'student',displayName:'Student'});
    await setDoc(doc(db,'answerKeys/passage'),{teacherId:'teacher',keys:[1]});
    await setDoc(doc(db,'attempts/result'),{studentId:'student',teacherId:'teacher',correct:1});
    await setDoc(doc(db,'assignments/task'),{studentId:'student',teacherId:'teacher'});
  });
});
after(async()=>{await env?.cleanup();});
test('student reads own result but not another student result or keys',async()=>{
  const db=env.authenticatedContext('student').firestore();
  await assertSucceeds(getDoc(doc(db,'attempts/result')));
  await assertFails(getDoc(doc(db,'answerKeys/passage')));
  await assertFails(getDoc(doc(env.authenticatedContext('other').firestore(),'attempts/result')));
});
test('clients cannot forge scores or promote roles',async()=>{
  const db=env.authenticatedContext('student').firestore();
  await assertFails(setDoc(doc(db,'attempts/fake'),{studentId:'student',teacherId:'teacher',correct:99}));
  await assertFails(setDoc(doc(db,'users/student'),{role:'teacher'}));
});
test('owner teacher can read keys; unrelated teacher and anonymous cannot',async()=>{
  await assertSucceeds(getDoc(doc(env.authenticatedContext('teacher').firestore(),'answerKeys/passage')));
  await assertFails(getDoc(doc(env.authenticatedContext('unrelated-teacher').firestore(),'answerKeys/passage')));
  await assertFails(getDoc(doc(env.unauthenticatedContext().firestore(),'attempts/result')));
});
test('queries must constrain ownership',async()=>{
  const db=env.authenticatedContext('teacher').firestore();
  await assertSucceeds(getDocs(query(collection(db,'attempts'),where('teacherId','==','teacher'))));
  await assertFails(getDocs(collection(db,'attempts')));
});
