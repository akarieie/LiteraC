import {
  type TakeAction,
  takeActions,
  takeBody,
  type TakeContext,
  uuid,
  validateTakeBody,
} from "./read_aloud.ts";
import { inspectAudio } from "./mp4.ts";

export type Recording = {
  id: string;
  take_id?: string | null;
  assignment_id: string;
  student_id: string;
  teacher_id: string;
  bytes: number;
  duration_ms: number;
  sha256: string;
  state: string;
  lease: string | null;
  accepted_at: string | null;
  expires_at: string | null;
};
export type Reservation =
  & { take_id?: string }
  & Pick<
    Recording,
    | "assignment_id"
    | "student_id"
    | "teacher_id"
    | "bytes"
    | "duration_ms"
    | "sha256"
  >;
export type Dependencies = {
  verify: (token: string) => Promise<{ uid: string }>;
  access: (
    assignment: string,
    token: string,
    uid: string,
  ) => Promise<
    {
      studentId: string;
      teacherId: string;
      role: string;
      readAloudMode?: string;
    }
  >;
  readAloud?: (
    action: TakeAction,
    context: TakeContext,
    body: any,
  ) => Promise<any>;
  reserve: (data: Reservation) => Promise<Recording>;
  begin: (id: string) => Promise<Recording>;
  finish: (id: string, lease: string) => Promise<Recording>;
  find: (assignment: string, take?: string) => Promise<Recording | null>;
  put: (row: Recording, bytes: Uint8Array) => Promise<boolean>;
  get: (row: Recording) => Promise<Uint8Array>;
  meter: (bytes: number) => Promise<void>;
  claimCleanup: () => Promise<Recording[]>;
  remove: (row: Recording) => Promise<void>;
  completeDelete: (id: string, lease: string) => Promise<void>;
  cleanupSecret: string;
  usage: () => Promise<
    {
      stored_bytes: number;
      capacity_bytes: number;
      egress_bytes: number;
      egress_capacity_bytes: number;
      egress_month: string;
    }
  >;
};
class Failure extends Error {
  status: number;
  constructor(status: number, code: string) {
    super(code);
    this.status = status;
  }
}
const json = (data: unknown, status = 200) =>
  new Response(JSON.stringify(data), {
    status,
    headers: {
      "content-type": "application/json",
      "cache-control": "no-store",
    },
  });
export async function digest(bytes: Uint8Array): Promise<string> {
  return Array.from(
    new Uint8Array(
      await crypto.subtle.digest("SHA-256", bytes as BufferSource),
    ),
    (b) => b.toString(16).padStart(2, "0"),
  ).join("");
}
async function secretMatches(a: string, b: string) {
  if (!a || !b) return false;
  const left = await digest(new TextEncoder().encode(a)),
    right = await digest(new TextEncoder().encode(b));
  let diff = 0;
  for (let i = 0; i < left.length; i++) {
    diff |= left.charCodeAt(i) ^ right.charCodeAt(i);
  }
  return diff === 0;
}
async function boundedBody(request: Request): Promise<Uint8Array> {
  const max = 2_000_000;
  const declared = request.headers.get("content-length");
  if (declared && (!/^\d+$/.test(declared) || Number(declared) > max)) {
    throw new Failure(413, "file-too-large");
  }
  const reader = request.body?.getReader();
  if (!reader) throw new Failure(400, "invalid-audio");
  const chunks: Uint8Array[] = [];
  let size = 0;
  try {
    while (true) {
      const next = await reader.read();
      if (next.done) break;
      size += next.value.length;
      if (size > max) {
        await reader.cancel();
        throw new Failure(413, "file-too-large");
      }
      chunks.push(next.value);
    }
  } finally {
    reader.releaseLock();
  }
  const bytes = new Uint8Array(size);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.length;
  }
  return bytes;
}
function metadata(row: Recording) {
  return {
    id: row.id,
    ...(row.take_id ? { takeId: row.take_id } : {}),
    assignmentId: row.assignment_id,
    state: row.state,
    bytes: row.bytes,
    durationMs: row.duration_ms,
    acceptedAt: row.accepted_at,
    expiresAt: row.expires_at,
    expiringSoon: !!row.expires_at &&
      Date.parse(row.expires_at) <= Date.now() + 7 * 86400000,
  };
}
export function createGateway(deps: Dependencies) {
  async function receiptData(
    row: Recording,
    snapshot?: Awaited<ReturnType<Dependencies["usage"]>>,
  ) {
    const b = snapshot ?? await deps.usage();
    const level = (used: number, capacity: number) =>
      used >= capacity * .9
        ? "blocked"
        : used >= capacity * .85
        ? "urgent"
        : used >= capacity * .7
        ? "warning"
        : "normal";
    const currentMonth = new Date().toISOString().slice(0, 7);
    return {
      ...metadata(row),
      usage: {
        storage: level(b.stored_bytes, b.capacity_bytes),
        egress: level(
          b.egress_month.startsWith(currentMonth) ? b.egress_bytes : 0,
          b.egress_capacity_bytes,
        ),
      },
    };
  }
  const receipt = async (row: Recording) => json(await receiptData(row));
  return async (request: Request): Promise<Response> => {
    try {
      const url = new URL(request.url);
      const action = url.searchParams.get("action") ?? "status";
      if (action === "cleanup") {
        if (request.method !== "POST") {
          throw new Failure(405, "method-not-allowed");
        }
        if (
          !await secretMatches(
            request.headers.get("x-cleanup-secret") ?? "",
            deps.cleanupSecret,
          )
        ) throw new Failure(401, "unauthorized");
        let deleted = 0, failed = 0, cursor = 0;
        const rows = await deps.claimCleanup();
        // 20 rows / 10 workers: at most two 40s I/O rounds plus the 20s
        // claim call, below the documented 120s Cron / 150s worker budgets.
        await Promise.all(
          Array.from({ length: Math.min(10, rows.length) }, async () => {
            while (cursor < rows.length) {
              const row = rows[cursor++];
              try {
                await deps.remove(row);
                await deps.completeDelete(row.id, row.lease!);
                deleted++;
              } catch {
                failed++;
              }
            }
          }),
        );
        return json({ deleted, failed });
      }
      if (!["status", "download", "upload", ...takeActions].includes(action)) {
        throw new Failure(400, "invalid-action");
      }
      if (
        request.method !==
          (["status", "takes"].includes(action) ? "GET" : "POST")
      ) {
        throw new Failure(405, "method-not-allowed");
      }
      const authorization = request.headers.get("authorization") ?? "";
      if (
        !authorization.startsWith("Bearer ") || authorization.length > 16384
      ) throw new Failure(401, "unauthorized");
      const token = authorization.slice(7);
      let uid: string;
      try {
        uid = (await deps.verify(token)).uid;
      } catch {
        throw new Failure(401, "recording-auth-required");
      }
      const assignment = url.searchParams.get("assignment") ?? "";
      if (!/^[A-Za-z0-9_-]{1,1500}$/.test(assignment)) {
        throw new Failure(400, "invalid-assignment");
      }
      const access = await deps.access(assignment, token, uid);
      const student = access.role === "student" && access.studentId === uid;
      const teacher = access.role === "teacher" && access.teacherId === uid;
      if (!student && !teacher || action === "upload" && !student) {
        throw new Failure(403, "forbidden");
      }
      const take = url.searchParams.get("take") ?? undefined;
      if (take !== undefined && !uuid(take)) {
        throw new Failure(400, "invalid-take");
      }
      if (takeActions.includes(action)) {
        if (!access.readAloudMode) {
          throw new Failure(409, "read-aloud-disabled");
        }
        if (
          ["grant-retry", "review"].includes(action)
            ? !teacher
            : action !== "takes" && !student
        ) throw new Failure(403, "forbidden");
        if (action === "sync-takes" && access.readAloudMode !== "practice") {
          throw new Failure(409, "practice-only");
        }
        if (action === "grant-retry" && access.readAloudMode !== "assessed") {
          throw new Failure(409, "assessed-only");
        }
        const body = action === "takes" ? {} : await takeBody(request);
        if (action !== "takes") validateTakeBody(action, body);
        if (!deps.readAloud) throw Error("database-unavailable");
        const result = await deps.readAloud(action as TakeAction, {
          assignmentId: assignment,
          studentId: access.studentId,
          teacherId: access.teacherId,
          mode: access.readAloudMode,
        }, body);
        // One budget read per response, even with a full retained take history.
        let usage: ReturnType<Dependencies["usage"]> | undefined;
        const hydrateReceipt = async (r: Recording) =>
          await receiptData(r, await (usage ??= deps.usage()));
        const hydrate = async (t: any) => ({
          ...t,
          receipt: t.receipt ? await hydrateReceipt(t.receipt) : null,
        });
        if (action === "start") return json(await hydrate(result));
        return json({
          ...result,
          takes: await Promise.all(result.takes.map(hydrate)),
          legacyReceipt: result.legacyReceipt
            ? await hydrateReceipt(result.legacyReceipt)
            : null,
        });
      }
      if (action === "upload") {
        if (access.readAloudMode && !take) {
          throw new Failure(409, "take-required");
        }
        if (!access.readAloudMode && take) {
          throw new Failure(409, "read-aloud-disabled");
        }
        if (
          request.headers.get("content-type")?.split(";")[0] !== "audio/mp4"
        ) throw new Failure(400, "invalid-audio");
        const bytes = await boundedBody(request);
        const media = inspectAudio(bytes);
        const hash = await digest(bytes);
        let row = await deps.reserve({
          ...(take ? { take_id: take } : {}),
          assignment_id: assignment,
          student_id: access.studentId,
          teacher_id: access.teacherId,
          bytes: bytes.length,
          duration_ms: media.durationMs,
          sha256: hash,
        });
        if (row.state === "accepted") return await receipt(row);
        if (["deleted", "deleting"].includes(row.state)) {
          throw new Failure(410, "recording-unavailable");
        }
        row = await deps.begin(row.id);
        if (row.state === "accepted") return await receipt(row);
        if (!await deps.put(row, bytes)) {
          // A prior upload may have finished before its receipt was committed.
          await deps.meter(row.bytes);
          const existing = await deps.get(row);
          if (
            existing.length !== row.bytes ||
            await digest(existing) !== row.sha256
          ) throw new Failure(409, "recording-conflict");
        }
        return await receipt(await deps.finish(row.id, row.lease!));
      }
      const row = await deps.find(assignment, take);
      if (!row) throw new Failure(404, "recording-not-found");
      if (
        row.student_id !== access.studentId ||
        row.teacher_id !== access.teacherId
      ) throw new Failure(403, "forbidden");
      if (action === "status") return await receipt(row);
      if (
        row.state !== "accepted" || !row.expires_at ||
        Date.parse(row.expires_at) <= Date.now()
      ) throw new Failure(410, "recording-unavailable");
      await deps.meter(row.bytes);
      const bytes = await deps.get(row);
      if (bytes.length !== row.bytes || await digest(bytes) !== row.sha256) {
        throw new Failure(503, "storage-unavailable");
      }
      return new Response(bytes as BodyInit, {
        headers: {
          "content-type": "audio/mp4",
          "cache-control": "no-store",
          "content-length": String(bytes.length),
        },
      });
    } catch (error) {
      if (error instanceof Failure) {
        return json({ code: error.message }, error.status);
      }
      const message = error instanceof Error ? error.message : "";
      const mapped: Record<string, number> = {
        "forbidden": 403,
        "invalid-request": 400,
        "invalid-take": 400,
        "invalid-transition": 400,
        "invalid-feedback": 400,
        "request-too-large": 413,
        "history-limit": 409,
        "take-limit": 409,
        "take-required": 409,
        "read-aloud-disabled": 409,
        "assessed-only": 409,
        "practice-only": 409,
        "retry-already-available": 409,
        "take-not-found": 404,
        "take-conflict": 409,
        "transition-conflict": 409,
        "sequence-conflict": 409,
        "practice-final-exists": 409,
        "invalid-audio": 400,
        "storage-limit": 429,
        "egress-limit": 429,
        "recording-conflict": 409,
        "recording-busy": 409,
        "recording-unavailable": 410,
      };
      return json({
        code: message in mapped ? message : "recording-service-unavailable",
      }, mapped[message] ?? 503);
    }
  };
}
