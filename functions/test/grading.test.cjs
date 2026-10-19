const { test } = require('node:test');
const assert = require('node:assert/strict');
const { grade, validateQuestions } = require('../lib/grading.js');
const questions = [{ prompt: 'Which?', options: ['A', 'B', 'C'], skill: 'Inference' },
{ prompt: 'Why?', options: ['A', 'B', 'C'], skill: 'Inference' }];
test('score counts correct answers and skill denominators', () => {
  assert.deepEqual(grade(questions, [1, 2], [1, 0]), { correct: 1, total: 2, skills: { Inference: [1, 2] } });
});
test('reject incomplete, out-of-range and non-integer answers', () => {
  for (const answers of [[1], [1, 3], [1, -1], [1, 1.5], ['1', 2]]) assert.throws(() => grade(questions, [1, 2], answers));
});
test('validate authoring input and answer keys', () => {
  assert.equal(validateQuestions(questions).length, 2);
  assert.throws(() => validateQuestions([]));
  assert.throws(() => validateQuestions([{ ...questions[0], skill: 'invented' }]));
  assert.throws(() => grade(questions, [1], [1, 2]));
});
