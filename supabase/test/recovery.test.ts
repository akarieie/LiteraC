import { test } from "node:test";
import assert from "node:assert/strict";
import { database } from "./database.ts";
import { audio } from "./fixtures.ts";
import {
  createGateway,
  type Dependencies,
} from "../functions/recording-gateway/gateway.ts";

for (const corrupt of [false, true]) {
  test(`storage succeeded, receipt lost; real lease recovery (corrupt=${corrupt})`, async () => {
    const db = await database();
    let object: Uint8Array | null = null;
    let loseReceipt = true;
    async function first(sql: string, args: unknown[] = []) {
      return JSON.parse(JSON.stringify((await db.query(sql, args)).rows[0]));
    }
    const deps: Dependencies = {
      verify: async () => ({ uid: "student" }),
      access: async () => ({
        studentId: "student",
        teacherId: "teacher",
        role: "student",
      }),
      reserve: (d) =>
        first("select * from reserve_recording($1,$2,$3,$4,$5,$6)", [
          d.assignment_id,
          d.student_id,
          d.teacher_id,
          d.bytes,
          d.duration_ms,
          d.sha256,
        ]),
      begin: (id) => first("select * from begin_recording($1)", [id]),
      finish: async (id, lease) => {
        if (loseReceipt) {
          loseReceipt = false;
          throw Error("network");
        }
        return first("select * from finish_recording($1,$2)", [id, lease]);
      },
      find: () => first("select * from recording_files"),
      put: async (_row, bytes) => {
        if (object) return false;
        object = bytes;
        return true;
      },
      get: async () => object!,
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
    const upload = () =>
      handle(
        new Request("https://test?action=upload&assignment=assignment", {
          method: "POST",
          headers: {
            authorization: "Bearer token",
            "content-type": "audio/mp4",
          },
          body: audio(),
        }),
      );
    try {
      assert.equal((await upload()).status, 503);
      assert.equal((await upload()).status, 409); // actual Postgres active lease
      await db.exec(
        "update recording_files set created_at=now()-interval '2 days'",
      );
      assert.equal(
        (await db.query("select * from claim_recording_cleanup()")).rows.length,
        0,
      );
      await db.exec(
        "update recording_files set lease_until=now()-interval '1 second'",
      );
      if (corrupt) object = new Uint8Array([9]);
      const response = await upload();
      assert.equal(response.status, corrupt ? 409 : 200);
      const row = await first("select * from recording_files");
      assert.equal(row.state, corrupt ? "uploading" : "accepted");
      assert.equal(
        (await first("select * from recording_budget")).stored_bytes,
        audio().length,
      );
    } finally {
      await db.close();
    }
  });
}
