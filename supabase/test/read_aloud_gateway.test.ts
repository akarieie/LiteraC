import { test } from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { database } from "./database.ts";
import { audio } from "./fixtures.ts";
import {
  createGateway,
  type Dependencies,
} from "../functions/recording-gateway/gateway.ts";
import { readAloudBackend } from "../functions/recording-gateway/read_aloud_backend.ts";
const id = (n: number) =>
  `00000000-0000-4000-8000-${String(n).padStart(12, "0")}`;
test("verified gateway and durable SQL preserve retries, ownership, imports, feedback, and current required/final", async () => {
  const db = await database();
  await db.exec(
    await readFile(
      new URL("../migrations/202610280002_read_aloud.sql", import.meta.url),
      "utf8",
    ),
  );
  let role = "student", uid = "student", loseStart = true, loseUpload = false;
  const objects = new Map<string, Uint8Array>();
  const first = async (sql: string, args: unknown[] = []) =>
    JSON.parse(JSON.stringify((await db.query(sql, args)).rows[0] ?? null));
  const rpc = async (name: string, body: any) => {
    const values = Object.values(body), names = Object.keys(body);
    const sql = `select * from ${name}(${
      names.map((key, i) => `${key} => $${i + 1}`).join(",")
    })`;
    const rows = JSON.parse(JSON.stringify((await db.query(sql, values)).rows));
    return ["start_read_aloud"].includes(name) ? rows : rows[0]?.[name] ?? null;
  };
  const trusted = readAloudBackend(rpc);
  const deps: Dependencies = {
    verify: async () => ({ uid }),
    access: async () => ({
      studentId: "student",
      teacherId: "teacher",
      role,
      readAloudMode: "assessed",
    }),
    readAloud: async (action, c, b) => {
      const result = await trusted(action, c, b);
      if (action === "start" && loseStart) {
        loseStart = false;
        throw Error("lost-response");
      }
      return result;
    },
    reserve: (d) =>
      first("select * from reserve_take_recording($1,$2,$3,$4,$5,$6,$7)", [
        d.assignment_id,
        d.student_id,
        d.teacher_id,
        d.take_id,
        d.bytes,
        d.duration_ms,
        d.sha256,
      ]),
    begin: (id) => first("select * from begin_recording($1)", [id]),
    finish: (id, lease) =>
      first("select * from finish_recording($1,$2)", [id, lease]),
    find: (a, t) =>
      first(
        "select * from recording_files where assignment_id=$1 and take_id=$2",
        [a, t],
      ),
    put: async (r, b) => {
      if (objects.has(r.id)) return false;
      objects.set(r.id, b);
      if (loseUpload) {
        loseUpload = false;
        throw Error("lost-storage-response");
      }
      return true;
    },
    get: async (r) => objects.get(r.id)!,
    meter: async (bytes) => {
      await db.query("select meter_recording_download($1)", [bytes]);
    },
    usage: () => first("select * from recording_budget"),
    claimCleanup: async () => [],
    remove: async () => {},
    completeDelete: async () => {},
    cleanupSecret: "secret",
  };
  const handle = createGateway(deps);
  const req = (action: string, b?: any, take?: string, a = "assignment") =>
    handle(
      new Request(
        `https://test?action=${action}&assignment=${a}${
          take ? `&take=${take}` : ""
        }`,
        {
          method: ["takes", "status"].includes(action) ? "GET" : "POST",
          headers: {
            authorization: "Bearer verified",
            "content-type": action === "upload"
              ? "audio/mp4"
              : "application/json",
          },
          body: action === "upload"
            ? audio()
            : b === undefined
            ? undefined
            : JSON.stringify(b),
        },
      ),
    );
  try {
    assert.equal((await req("upload")).status, 409);
    assert.equal(
      (await db.query("select * from recording_files")).rows.length,
      0,
    );
    assert.equal(
      (await req("sync-takes", {
        takes: [{ id: id(90), origin: "online", events: [] }],
      })).status,
      409,
    );
    assert.equal((await req("start", { requestId: id(1) })).status, 503);
    const firstTake = await (await req("start", { requestId: id(1) })).json();
    assert.equal(firstTake.ordinal, 1);
    assert.equal(firstTake.origin, "online");
    assert.equal((await req("start", { requestId: id(2) })).status, 409);
    uid = "teacher";
    role = "teacher";
    assert.equal((await req("grant-retry", { requestId: id(10) })).status, 200);
    let h = await (await req("grant-retry", { requestId: id(10) })).json();
    assert.equal(h.requiredTakeId, firstTake.id);
    assert.equal(h.remainingStarts, 1);
    assert.equal((await req("start", { requestId: id(2) })).status, 403);
    uid = "student";
    role = "student";
    const newer = await (await req("start", { requestId: id(2) })).json();
    await req("transition", {
      takeId: newer.id,
      sequence: 1,
      state: "started",
      deviceAt: null,
    });
    assert.equal(
      (await req("transition", {
        takeId: newer.id,
        sequence: 1,
        state: "failed",
        deviceAt: null,
      })).status,
      409,
    );
    // The immutable queued payload survives a prolonged upload outage and cleanup.
    loseUpload = true;
    assert.equal((await req("upload", undefined, newer.id)).status, 503);
    const oldReservation = await first(
      "select * from recording_files where take_id=$1",
      [newer.id],
    );
    await db.query(
      "update recording_files set created_at=now()-interval '25 hours',lease_until=now()-interval '1 second' where id=$1",
      [oldReservation.id],
    );
    const cleanup = await first("select * from claim_recording_cleanup()");
    assert.equal((await req("upload", undefined, newer.id)).status, 410);
    objects.delete(cleanup.id);
    await db.query("select complete_recording_delete($1,$2)", [
      cleanup.id,
      cleanup.lease,
    ]);
    const revivedResponse = await req("upload", undefined, newer.id);
    assert.equal(revivedResponse.status, 200);
    const received = await revivedResponse.json();
    assert.notEqual(received.id, oldReservation.id);
    // A delayed old Storage DELETE and SQL completion cannot remove revived bytes.
    objects.delete(cleanup.id);
    await assert.rejects(
      db.query("select complete_recording_delete($1,$2)", [
        cleanup.id,
        cleanup.lease,
      ]),
    );
    assert.equal((await req("download", undefined, newer.id)).status, 200);
    assert.equal(
      (await db.query("select * from read_aloud_takes")).rows.length,
      2,
    );
    assert.equal(received.takeId, newer.id);
    assert.equal(received.state, "accepted");
    assert.equal((await req("upload", undefined, firstTake.id)).status, 200);
    h = await (await req("takes")).json();
    assert.equal(h.currentFinalTakeId, newer.id);
    assert.equal(h.requiredTakeId, newer.id);
    assert.equal(h.takes.length, 2);
    assert.equal(h.takes[0].superseded, true);
    assert.equal(h.takes[0].receipt.takeId, firstTake.id);
    assert.equal(h.takes[1].events[0].state, "started");
    assert.equal(
      (await req("review", { takeId: firstTake.id, feedback: "Good pace" }))
        .status,
      403,
    );
    uid = "teacher";
    role = "teacher";
    assert.equal(
      (await req("review", { takeId: firstTake.id, feedback: "Good pace" }))
        .status,
      200,
    );
    assert.equal((await req("download", undefined, newer.id)).status, 200);
    assert.equal(
      (await req("status", undefined, newer.id, "another")).status,
      404,
    );
    uid = "student";
    role = "student";
    h = await (await req("takes")).json();
    assert.equal(h.takes[0].feedback, "Good pace");
    assert.ok(h.takes[0].reviewedAt);
    await db.exec(
      "update recording_files set expires_at=now()-interval '1 day'",
    );
    assert.equal((await req("download", undefined, newer.id)).status, 410);
    assert.equal((await req("status", undefined, newer.id)).status, 200);
  } finally {
    await db.close();
  }
});
