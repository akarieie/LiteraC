export interface Question { prompt: string; options: string[]; skill: string; }
export const skills = ['Main idea', 'Supporting details', 'Inference', 'Vocabulary'];
export function validateQuestions(value: unknown): Question[] {
  if (!Array.isArray(value) || value.length < 1 || value.length > 10) throw new Error('Use 1–10 questions.');
  return value.map((q) => {
    if (!q || typeof q.prompt !== 'string' || !q.prompt.trim() || q.prompt.length > 1000 ||
      !skills.includes(q.skill) || !Array.isArray(q.options) || q.options.length !== 3 ||
      q.options.some((o: unknown) => typeof o !== 'string' || !o.trim() || o.length > 500)) throw new Error('Invalid question.');
    return { prompt: q.prompt.trim(), options: q.options.map((o: string) => o.trim()), skill: q.skill };
  });
}
export function grade(questions: Question[], keys: number[], answers: unknown) {
  if (!Array.isArray(answers) || answers.length !== questions.length) throw new Error('Answer every question.');
  if (keys.length !== questions.length) throw new Error('Invalid answer key.');
  let correct = 0;
  const counts: Record<string, [number, number]> = {};
  questions.forEach((q, i) => {
    if (!Number.isInteger(answers[i]) || answers[i] < 0 || answers[i] >= q.options.length ||
      !Number.isInteger(keys[i]) || keys[i] < 0 || keys[i] >= q.options.length) throw new Error('Invalid answer.');
    const ok = keys[i] === answers[i];
    if (ok) correct++;
    counts[q.skill] ??= [0, 0]; counts[q.skill][0] += ok ? 1 : 0; counts[q.skill][1]++;
  });
  return { correct, total: questions.length, skills: counts };
}
