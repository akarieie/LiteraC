import { readAloudBackend } from "./read_aloud_backend.ts";
import { verifyFirebaseToken } from "./auth.ts";
import type { Dependencies, Recording } from "./gateway.ts";

// Secrets stay here, inside the Edge Function. Firestore calls deliberately use
// the user's Firebase token, not administrator credentials, to enforce Rules.
export function backend(
  config: {
    url: string;
    serviceKey: string;
    firebaseProject: string;
    cleanupSecret: string;
  },
  fetcher: typeof fetch = fetch,
): Dependencies {
  const root = config.url.replace(/\/$/, "");
  const headers = {
    apikey: config.serviceKey,
    authorization: `Bearer ${config.serviceKey}`,
  };
  async function response(url: string, init: RequestInit = {}) {
    return await fetcher(url, { ...init, signal: AbortSignal.timeout(20000) });
  }
  async function rpc(name: string, body: unknown): Promise<any> {
    const r = await response(`${root}/rest/v1/rpc/${name}`, {
      method: "POST",
      headers: { ...headers, "content-type": "application/json" },
      body: JSON.stringify(body),
    });
    if (!r.ok) {
      const data = await r.json().catch(() => ({}));
      throw Error(data.message ?? "database-unavailable");
    }
    return r.status === 204 ? null : await r.json();
  }
  const path = (r: Recording) => `${encodeURIComponent(r.id)}.m4a`;
  async function document(
    kind: string,
    id: string,
    token: string,
  ): Promise<Record<string, any>> {
    const r = await response(
      `https://firestore.googleapis.com/v1/projects/${
        encodeURIComponent(config.firebaseProject)
      }/databases/(default)/documents/${kind}/${encodeURIComponent(id)}`,
      { headers: { authorization: `Bearer ${token}` } },
    );
    if (r.status === 403 || r.status === 404 || r.status === 401) {
      throw Error("forbidden");
    }
    if (!r.ok) throw Error("firestore-unavailable");
    const data = await r.json();
    return data.fields ?? {};
  }
  return {
    verify: (token) => verifyFirebaseToken(token, config.firebaseProject),
    access: async (assignment, token, uid) => {
      const profile = await document("users", uid, token);
      const row = await document("assignments", assignment, token);
      const studentId = row.studentId?.stringValue,
        teacherId = row.teacherId?.stringValue,
        role = profile.role?.stringValue;
      if (
        typeof studentId !== "string" || typeof teacherId !== "string" ||
        !["teacher", "student"].includes(role)
      ) throw Error("forbidden");
      const mode = row.readAloudMode?.stringValue;
      if (row.readAloudMode && !["practice", "assessed"].includes(mode)) {
        throw Error("forbidden");
      }
      return {
        studentId,
        teacherId,
        role,
        ...(mode ? { readAloudMode: mode } : {}),
      };
    },
    readAloud: readAloudBackend(rpc),
    reserve: async (d) =>
      (await rpc(d.take_id ? "reserve_take_recording" : "reserve_recording", {
        ...(d.take_id ? { p_take: d.take_id } : {}),
        p_assignment: d.assignment_id,
        p_student: d.student_id,
        p_teacher: d.teacher_id,
        p_bytes: d.bytes,
        p_duration: d.duration_ms,
        p_sha: d.sha256,
      }))[0],
    begin: async (id) => (await rpc("begin_recording", { p_id: id }))[0],
    finish: async (id, lease) =>
      (await rpc("finish_recording", { p_id: id, p_lease: lease }))[0],
    find: async (assignment, take) => {
      const r = await response(
        `${root}/rest/v1/recording_files?assignment_id=eq.${
          encodeURIComponent(assignment)
        }&take_id=${
          take ? `eq.${encodeURIComponent(take)}` : "is.null"
        }&select=*`,
        { headers },
      );
      if (!r.ok) throw Error("database-unavailable");
      return (await r.json())[0] ?? null;
    },
    put: async (row, bytes) => {
      const r = await response(
        `${root}/storage/v1/object/reading-recordings/${path(row)}`,
        {
          method: "POST",
          headers: {
            ...headers,
            "content-type": "audio/mp4",
            "x-upsert": "false",
          },
          body: bytes as BodyInit,
        },
      );
      if (r.ok) return true;
      const data = await r.json().catch(() => ({}));
      if (
        r.status === 409 || data.statusCode === "409" ||
        data.error === "Duplicate"
      ) return false;
      throw Error("storage-unavailable");
    },
    get: async (row) => {
      const r = await response(
        `${root}/storage/v1/object/authenticated/reading-recordings/${
          path(row)
        }`,
        { headers },
      );
      if (!r.ok) throw Error("storage-unavailable");
      // Bucket and ledger both cap objects; still reject inconsistent responses.
      if (Number(r.headers.get("content-length")) > 2000000) {
        throw Error("storage-unavailable");
      }
      const bytes = new Uint8Array(await r.arrayBuffer());
      if (bytes.length > 2000000) throw Error("storage-unavailable");
      return bytes;
    },
    meter: async (bytes) => {
      await rpc("meter_recording_download", { p_bytes: bytes });
    },
    claimCleanup: () => rpc("claim_recording_cleanup", {}),
    remove: async (row) => {
      const r = await response(`${root}/storage/v1/object/reading-recordings`, {
        method: "DELETE",
        headers: { ...headers, "content-type": "application/json" },
        body: JSON.stringify({ prefixes: [`${row.id}.m4a`] }),
      });
      if (!r.ok) throw Error("storage-unavailable");
    },
    completeDelete: async (id, lease) => {
      await rpc("complete_recording_delete", { p_id: id, p_lease: lease });
    },
    cleanupSecret: config.cleanupSecret,
    usage: async () => {
      const r = await response(`${root}/rest/v1/recording_budget?select=*`, {
        headers,
      });
      if (!r.ok) throw Error("database-unavailable");
      return (await r.json())[0];
    },
  };
}
