import { test } from "node:test";
import assert from "node:assert/strict";
import { backend } from "../functions/recording-gateway/backend.ts";

test("Firestore uses the caller token, metadata filters and Storage use only the server key", async () => {
  const calls: { url: string; init: RequestInit }[] = [];
  const fetcher: typeof fetch = async (input, init = {}) => {
    const url = String(input);
    calls.push({ url, init });
    if (url.includes("/users/")) {
      return Response.json({ fields: { role: { stringValue: "student" } } });
    }
    if (url.includes("/assignments/")) {
      return Response.json({
        fields: {
          studentId: { stringValue: "s" },
          teacherId: { stringValue: "t" },
        },
      });
    }
    if (url.includes("recording_files?")) return Response.json([]);
    if (url.includes("/rpc/")) return Response.json([{ id: "receipt" }]);
    return Response.json({ statusCode: "409", error: "Duplicate" }, {
      status: 400,
    });
  };
  const b = backend({
    url: "https://project.supabase.co",
    serviceKey: "private",
    firebaseProject: "reading-1eb24",
    cleanupSecret: "cleanup",
  }, fetcher);
  assert.deepEqual(await b.access("class_material_s", "user-token", "s"), {
    studentId: "s",
    teacherId: "t",
    role: "student",
  });
  assert.equal(
    new Headers(calls[0].init.headers).get("authorization"),
    "Bearer user-token",
  );
  assert.equal(new Headers(calls[0].init.headers).has("apikey"), false);
  assert.equal(await b.find("class_material_s"), null);
  assert.equal(
    new Headers(calls[2].init.headers).get("authorization"),
    "Bearer private",
  );
  assert.equal(
    new URL(calls[2].url).searchParams.get("assignment_id"),
    "eq.class_material_s",
  );
  const data = { id: "uuid" } as any;
  assert.equal(await b.put(data, new Uint8Array([1])), false);
  assert.equal(new Headers(calls[3].init.headers).get("x-upsert"), "false");
  await b.completeDelete("uuid", "lease");
  assert.deepEqual(JSON.parse(calls[4].init.body as string), {
    p_id: "uuid",
    p_lease: "lease",
  });
});
test("Firestore denied/missing profiles never fall back to administrator access", async () => {
  const b = backend({
    url: "https://project.supabase.co",
    serviceKey: "private",
    firebaseProject: "reading-1eb24",
    cleanupSecret: "cleanup",
  }, async () => new Response("", { status: 403 }));
  await assert.rejects(b.access("assignment", "user-token", "s"), /forbidden/);
});
test("assignment read-aloud mode and take filter are trusted Firestore metadata", async () => {
  const calls: { url: string; init: RequestInit }[] = [];
  const b = backend({
    url: "https://project.supabase.co",
    serviceKey: "private",
    firebaseProject: "reading",
    cleanupSecret: "cleanup",
  }, async (input, init = {}) => {
    const url = String(input);
    calls.push({ url, init });
    if (url.includes("/users/")) {
      return Response.json({ fields: { role: { stringValue: "student" } } });
    }
    if (url.includes("/assignments/")) {
      return Response.json({
        fields: {
          studentId: { stringValue: "s" },
          teacherId: { stringValue: "t" },
          readAloudMode: { stringValue: "assessed" },
        },
      });
    }
    return Response.json([]);
  });
  assert.equal(
    (await b.access("a", "caller-token", "s")).readAloudMode,
    "assessed",
  );
  await b.find("a", "00000000-0000-4000-8000-000000000001");
  assert.equal(
    new URL(calls[2].url).searchParams.get("take_id"),
    "eq.00000000-0000-4000-8000-000000000001",
  );
  await b.reserve({
    assignment_id: "a",
    student_id: "s",
    teacher_id: "t",
    take_id: "take",
    bytes: 10,
    duration_ms: 100,
    sha256: "a".repeat(64),
  });
  assert.match(calls[3].url, /reserve_take_recording/);
  assert.equal(JSON.parse(calls[3].init.body as string).p_take, "take");
});
