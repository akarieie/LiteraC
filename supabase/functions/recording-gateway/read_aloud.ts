/** JSON boundary validation. Caller/ownership/mode are never read from bodies. */
export type TakeContext = {
  assignmentId: string;
  studentId: string;
  teacherId: string;
  mode: string;
};
export type TakeAction =
  | "takes"
  | "start"
  | "sync-takes"
  | "transition"
  | "grant-retry"
  | "review";
export const takeActions = [
  "takes",
  "start",
  "sync-takes",
  "transition",
  "grant-retry",
  "review",
];
export const uuid = (v: unknown): v is string =>
  typeof v === "string" &&
  /^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(v);
const states = [
  "started",
  "stopped",
  "interrupted",
  "failed",
  "discarded",
  "selected",
];
const time = (v: unknown) =>
  v == null ||
  typeof v === "string" && v.length <= 40 &&
    /^\d{4}-\d\d-\d\dT.*(?:Z|[+-]\d\d:\d\d)$/.test(v) &&
    Number.isFinite(Date.parse(v));
const event = (e: any) =>
  e && Number.isInteger(e.sequence) && e.sequence >= 1 && e.sequence <= 64 &&
  states.includes(e.state) && time(e.deviceAt);
export function validateTakeBody(action: string, b: any) {
  if (!b || typeof b !== "object" || Array.isArray(b)) {
    throw Error("invalid-request");
  }
  if (["start", "grant-retry"].includes(action) && !uuid(b.requestId)) {
    throw Error("invalid-request");
  }
  if (action === "start" && !time(b.deviceStartedAt)) {
    throw Error("invalid-request");
  }
  if (action === "transition" && (!uuid(b.takeId) || !event(b))) {
    throw Error("invalid-transition");
  }
  if (
    action === "review" &&
    (!uuid(b.takeId) || typeof b.feedback !== "string" ||
      b.feedback.length > 4000)
  ) throw Error("invalid-feedback");
  if (action === "sync-takes") {
    if (!Array.isArray(b.takes) || b.takes.length > 20) {
      throw Error("history-limit");
    }
    for (const t of b.takes) {
      if (
        !uuid(t?.id) || !time(t.deviceStartedAt) || !Array.isArray(t.events)
      ) throw Error("invalid-request");
      if (t.events.length > 64) throw Error("history-limit");
      if (!t.events.every(event)) throw Error("invalid-transition");
    }
  }
}
export async function takeBody(request: Request) {
  if (
    request.headers.get("content-type")?.split(";")[0] !== "application/json"
  ) throw Error("invalid-request");
  const reader = request.body?.getReader();
  if (!reader) throw Error("invalid-request");
  const chunks: Uint8Array[] = [];
  let count = 0;
  try {
    while (true) {
      const next = await reader.read();
      if (next.done) break;
      count += next.value.length;
      if (count > 262144) {
        await reader.cancel();
        throw Error("request-too-large");
      }
      chunks.push(next.value);
    }
  } finally {
    reader.releaseLock();
  }
  const bytes = new Uint8Array(count);
  let offset = 0;
  for (const c of chunks) {
    bytes.set(c, offset);
    offset += c.length;
  }
  try {
    return JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes));
  } catch {
    throw Error("invalid-request");
  }
}
