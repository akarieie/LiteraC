import { test } from "node:test";
import assert from "node:assert/strict";

import { PGlite } from "@electric-sql/pglite";
import { database } from "./database.ts";

const hash = "a".repeat(64);
const reserve = (db: PGlite, assignment = "assignment", sha = hash) =>
  db.query<any>(
    "select * from public.reserve_recording($1,$2,$3,$4,$5,$6)",
    [assignment, "student", "teacher", 1000, 30000, sha],
  );

test("failed cleanup leases do not monopolize the next batch over fresh expired files", async () => {
  const db = await database();
  try {
    for (let i = 0; i < 21; i++) await reserve(db, `assignment-${i}`);
    await db.exec(
      "update recording_files set created_at=now()-interval '2 days'",
    );
    const first = await db.query<any>(
      "select * from claim_recording_cleanup()",
    );
    assert.equal(first.rows.length, 20);
    const fresh = (await db.query<any>(
      "select id from recording_files where state='pending'",
    )).rows[0].id;
    await db.query(
      "update recording_files set created_at=now()-interval '25 hours' where id=$1",
      [fresh],
    );
    await db.exec(
      "update recording_files set lease_until=now()-interval '1 minute' where state='deleting'",
    );
    const next = await db.query<any>("select * from claim_recording_cleanup()");
    assert.ok(next.rows.some((row) => row.id === fresh));
  } finally {
    await db.close();
  }
});

test("atomically reserves bytes, preserves first file, commits once and retains deletion tombstone", async () => {
  const db = await database();
  try {
    const row = (await reserve(db)).rows[0];
    assert.equal(row.bytes, 1000);
    assert.equal((await reserve(db)).rows[0].id, row.id);
    await assert.rejects(
      reserve(db, "assignment", "b".repeat(64)),
      /recording-conflict/,
    );
    const lease =
      (await db.query<any>("select * from begin_recording($1)", [row.id]))
        .rows[0].lease;
    await assert.rejects(
      db.query("select * from begin_recording($1)", [row.id]),
      /recording-busy/,
    );
    await db.query("select * from finish_recording($1,$2)", [row.id, lease]);
    const accepted =
      (await db.query<any>("select * from finish_recording($1,$2)", [
        row.id,
        lease,
      ])).rows[0];
    assert.equal(accepted.state, "accepted");
    assert.equal(
      Math.round(
        (Date.parse(accepted.expires_at) - Date.parse(accepted.accepted_at)) /
          86400000,
      ),
      30,
    );
    await db.exec(
      "update recording_files set expires_at=now()-interval '1 day'",
    );
    const deleting =
      (await db.query<any>("select * from claim_recording_cleanup()")).rows[0];
    assert.equal(deleting.state, "deleting");
    assert.equal(
      (await db.query<any>("select stored_bytes from recording_budget")).rows[0]
        .stored_bytes,
      1000,
    );
    await assert.rejects(
      db.query("select complete_recording_delete($1,$2)", [
        row.id,
        "00000000-0000-0000-0000-000000000000",
      ]),
      /lease-mismatch/,
    );
    await db.query("select complete_recording_delete($1,$2)", [
      row.id,
      deleting.lease,
    ]);
    assert.equal(
      (await db.query<any>("select stored_bytes from recording_budget")).rows[0]
        .stored_bytes,
      0,
    );
    assert.equal((await reserve(db)).rows[0].state, "deleted");
  } finally {
    await db.close();
  }
});
test("quota race admits only one reservation, and download budget cannot overrun", async () => {
  const db = await database();
  try {
    await db.exec(
      "update recording_budget set capacity_bytes=2000,egress_capacity_bytes=2000",
    );
    const results = await Promise.allSettled([
      reserve(db, "one"),
      reserve(db, "two"),
    ]);
    assert.equal(results.filter((r) => r.status === "fulfilled").length, 1);
    await db.query("select meter_recording_download($1)", [500]);
    await assert.rejects(
      db.query("select meter_recording_download($1)", [500]),
      /egress-limit/,
    );
    assert.equal(
      (await db.query<any>("select egress_bytes from recording_budget")).rows[0]
        .egress_bytes,
      1000,
    );
  } finally {
    await db.close();
  }
});
test("clients cannot read ledger, reserve quotas or bypass gateway with a broad storage policy", async () => {
  const db = await database();
  try {
    await db.exec(
      "create policy broad on storage.objects for all to authenticated using (true) with check (true)",
    );
    await db.exec("set role authenticated");
    await assert.rejects(
      db.query("select * from recording_files"),
      /permission denied/,
    );
    await assert.rejects(reserve(db), /permission denied/);
    await assert.rejects(
      db.query(
        "insert into storage.objects values(gen_random_uuid(),'reading-recordings')",
      ),
      /row-level security/,
    );
    await db.exec("reset role");
    await db.exec("set role anon");
    await assert.rejects(reserve(db), /permission denied/);
  } finally {
    await db.close();
  }
});
