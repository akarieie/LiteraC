import { test } from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { database } from "./database.ts";
const id = (n: number) =>
  `00000000-0000-4000-8000-${String(n).padStart(12, "0")}`;
async function setup() {
  const db = await database();
  await db.exec(
    await readFile(
      new URL("../migrations/202610280002_read_aloud.sql", import.meta.url),
      "utf8",
    ),
  );
  return db;
}
const start = (db: any, n = 1, mode = "assessed") =>
  db.query("select * from start_read_aloud($1,$2,$3,$4,$5,$6)", [
    "a",
    "s",
    "t",
    mode,
    id(n),
    null,
  ]);
test("durable start request id, multi-device allowance and duplicate grant", async () => {
  const db = await setup();
  try {
    const a = (await start(db)).rows[0];
    assert.equal(a.ordinal, 1);
    assert.equal((await start(db)).rows[0].id, a.id);
    await assert.rejects(start(db, 2), /take-limit/);
    await db.query("select grant_read_aloud_retry($1,$2,$3,$4)", [
      "a",
      "s",
      "t",
      id(10),
    ]);
    await db.query("select grant_read_aloud_retry($1,$2,$3,$4)", [
      "a",
      "s",
      "t",
      id(10),
    ]);
    const b = (await start(db, 2)).rows[0];
    assert.equal(b.ordinal, 2);
    await assert.rejects(start(db, 3), /take-limit/);
    const state =
      (await db.query("select * from read_aloud_assignments")).rows[0];
    assert.equal(state.required_take_id, b.id);
    assert.equal(
      (await db.query("select * from read_aloud_takes where id=$1", [a.id]))
        .rows[0].superseded,
      true,
    );
  } finally {
    await db.close();
  }
});
test("late old upload retains history and cannot regress current final; review persists", async () => {
  const db = await setup();
  try {
    const a = (await start(db)).rows[0];
    await db.query("select grant_read_aloud_retry($1,$2,$3,$4)", [
      "a",
      "s",
      "t",
      id(10),
    ]);
    const b = (await start(db, 2)).rows[0];
    async function upload(take: string) {
      const f = (await db.query(
        "select * from reserve_take_recording($1,$2,$3,$4,$5,$6,$7)",
        ["a", "s", "t", take, 1000, 30000, "a".repeat(64)],
      )).rows[0];
      const l =
        (await db.query("select * from begin_recording($1)", [f.id])).rows[0];
      await db.query("select * from finish_recording($1,$2)", [f.id, l.lease]);
      return f;
    }
    await upload(b.id);
    await upload(a.id);
    assert.equal(
      (await db.query(
        "select current_final_take_id from read_aloud_assignments",
      )).rows[0].current_final_take_id,
      b.id,
    );
    await db.query("select review_read_aloud($1,$2,$3,$4)", [
      "a",
      "t",
      a.id,
      "Clear reading",
    ]);
    assert.equal(
      (await db.query("select feedback from read_aloud_takes where id=$1", [
        a.id,
      ])).rows[0].feedback,
      "Clear reading",
    );
    await assert.rejects(
      db.query("select review_read_aloud($1,$2,$3,$4)", [
        "a",
        "other",
        a.id,
        "bad",
      ]),
      /forbidden/,
    );
  } finally {
    await db.close();
  }
});
test("offline practice import stays unverified, append-only and bounded", async () => {
  const db = await setup();
  try {
    const data = [{
      id: id(30),
      deviceStartedAt: "2026-10-28T00:00:00Z",
      events: [{ sequence: 1, state: "started", deviceAt: null }],
    }];
    const args = ["a", "s", "t", "practice", JSON.stringify(data)];
    await db.query("select sync_read_aloud_takes($1,$2,$3,$4,$5::jsonb)", args);
    await db.query("select sync_read_aloud_takes($1,$2,$3,$4,$5::jsonb)", args);
    assert.equal(
      (await db.query("select * from read_aloud_takes")).rows[0].origin,
      "offline",
    );
    assert.equal(
      (await db.query("select * from read_aloud_events")).rows.length,
      1,
    );
    await assert.rejects(
      db.query("select sync_read_aloud_takes($1,$2,$3,$4,$5::jsonb)", [
        "b",
        "s",
        "t",
        "assessed",
        JSON.stringify(data),
      ]),
      /practice-only/,
    );
    await assert.rejects(
      db.query("select sync_read_aloud_takes($1,$2,$3,$4,$5::jsonb)", [
        "a",
        "s",
        "t",
        "practice",
        JSON.stringify(Array(21).fill(data[0])),
      ]),
      /history-limit/,
    );
  } finally {
    await db.close();
  }
});
test("additive migration preserves legacy reservation, counters and leases without inventing takes", async () => {
  const db = await database();
  try {
    const f =
      (await db.query("select * from reserve_recording($1,$2,$3,$4,$5,$6)", [
        "legacy",
        "s",
        "t",
        1000,
        30000,
        "a".repeat(64),
      ])).rows[0];
    await db.exec(
      await readFile(
        new URL("../migrations/202610280002_read_aloud.sql", import.meta.url),
        "utf8",
      ),
    );
    const after = (await db.query("select * from recording_files")).rows[0];
    assert.equal(after.id, f.id);
    assert.equal(after.take_id, null);
    assert.equal(
      (await db.query("select * from recording_budget")).rows[0].stored_bytes,
      1000,
    );
    assert.equal(
      (await db.query("select * from read_aloud_takes")).rows.length,
      0,
    );
    const l =
      (await db.query("select * from begin_recording($1)", [f.id])).rows[0];
    await db.query("select * from finish_recording($1,$2)", [f.id, l.lease]);
  } finally {
    await db.close();
  }
});
test("competing starts/grants serialize and grants alone do not change required take", async () => {
  const db = await setup();
  try {
    const competing = await Promise.allSettled([start(db, 1), start(db, 2)]);
    assert.equal(competing.filter((r) => r.status === "fulfilled").length, 1);
    const a = (await db.query<any>("select * from read_aloud_takes")).rows[0];
    const grants = await Promise.allSettled([
      db.query("select grant_read_aloud_retry($1,$2,$3,$4)", [
        "a",
        "s",
        "t",
        id(10),
      ]),
      db.query("select grant_read_aloud_retry($1,$2,$3,$4)", [
        "a",
        "s",
        "t",
        id(11),
      ]),
    ]);
    assert.equal(grants.filter((r) => r.status === "fulfilled").length, 1);
    assert.equal(
      (await db.query<any>(
        "select required_take_id from read_aloud_assignments",
      )).rows[0].required_take_id,
      a.id,
    );
    const same = await Promise.all([start(db, 3), start(db, 3)]);
    assert.equal(same[0].rows[0].id, same[1].rows[0].id);
    await assert.rejects(start(db, 4), /take-limit/);
  } finally {
    await db.close();
  }
});
test("practice import cannot relabel online takes, mutate events or silently drop capped histories", async () => {
  const db = await setup();
  try {
    const online = (await start(db, 1, "practice")).rows[0];
    const sync = (takes: any[]) =>
      db.query("select sync_read_aloud_takes($1,$2,$3,$4,$5::jsonb)", [
        "a",
        "s",
        "t",
        "practice",
        JSON.stringify(takes),
      ]);
    await assert.rejects(
      sync([{ id: online.id, deviceStartedAt: null, events: [] }]),
      /take-conflict/,
    );
    const offline = {
      id: id(30),
      deviceStartedAt: null,
      events: [{ sequence: 1, state: "started", deviceAt: null }],
    };
    await sync([offline]);
    await assert.rejects(
      sync([{
        ...offline,
        events: [{ sequence: 1, state: "failed", deviceAt: null }],
      }]),
      /transition-conflict/,
    );
    await assert.rejects(
      sync([{
        ...offline,
        events: Array.from(
          { length: 65 },
          (_, i) => ({ sequence: i + 1, state: "stopped", deviceAt: null }),
        ),
      }]),
      /history-limit/,
    );
    assert.equal(
      (await db.query<any>("select * from read_aloud_events")).rows.length,
      1,
    );
    const ids = Array.from(
      { length: 98 },
      (_, i) => ({ id: id(100 + i), deviceStartedAt: null, events: [] }),
    );
    for (let i = 0; i < ids.length; i += 20) await sync(ids.slice(i, i + 20));
    await assert.rejects(
      sync([{ id: id(999), deviceStartedAt: null, events: [] }]),
      /history-limit/,
    );
    assert.equal(
      (await db.query<any>("select * from read_aloud_takes")).rows.length,
      100,
    );
  } finally {
    await db.close();
  }
});
test("practice final is immutable across takes and retry receipts do not reserve more quota", async () => {
  const db = await setup();
  try {
    const a = (await start(db, 1, "practice")).rows[0],
      b = (await start(db, 2, "practice")).rows[0];
    const reserve = (take: string) =>
      db.query<any>(
        "select * from reserve_take_recording($1,$2,$3,$4,$5,$6,$7)",
        ["a", "s", "t", take, 1000, 30000, "a".repeat(64)],
      );
    const file = (await reserve(a.id)).rows[0];
    assert.equal((await reserve(a.id)).rows[0].id, file.id);
    await assert.rejects(reserve(b.id), /practice-final-exists/);
    const l =
      (await db.query<any>("select * from begin_recording($1)", [file.id]))
        .rows[0];
    await db.query("select * from finish_recording($1,$2)", [file.id, l.lease]);
    assert.equal(
      (await db.query<any>("select stored_bytes from recording_budget")).rows[0]
        .stored_bytes,
      1000,
    );
    await assert.rejects(start(db, 3, "practice"), /take-limit/);
    await db.exec(
      "update recording_files set expires_at=now()-interval '1 day'",
    );
    const doomed =
      (await db.query<any>("select * from claim_recording_cleanup()")).rows[0];
    await db.query("select complete_recording_delete($1,$2)", [
      file.id,
      doomed.lease,
    ]);
    assert.equal((await reserve(a.id)).rows[0].state, "deleted");
    await assert.rejects(reserve(b.id), /practice-final-exists/);
    const h =
      (await db.query<any>("select read_aloud_history($1,$2,$3,$4) as h", [
        "a",
        "s",
        "t",
        "practice",
      ])).rows[0].h;
    assert.equal(h.takes[0].state, "received");
    assert.equal(h.currentFinalTakeId, a.id);
    assert.ok(h.takes[0].receipt.accepted_at);
  } finally {
    await db.close();
  }
});
test("new history metadata and authorization functions are service-only", async () => {
  const db = await setup();
  try {
    await db.exec("set role authenticated");
    await assert.rejects(start(db), /permission denied/);
    for (
      const table of [
        "read_aloud_assignments",
        "read_aloud_takes",
        "read_aloud_events",
        "read_aloud_grants",
      ]
    ) {
      await assert.rejects(
        db.query(`select * from ${table}`),
        /permission denied/,
      );
    }
    await db.exec("reset role; set role service_role");
    assert.equal((await start(db)).rows[0].ordinal, 1);
    await db.exec("reset role; set role anon");
    await assert.rejects(
      db.query("select read_aloud_history($1,$2,$3,$4)", [
        "a",
        "s",
        "t",
        "assessed",
      ]),
      /permission denied/,
    );
  } finally {
    await db.close();
  }
});
for (const mode of ["assessed", "practice"]) {
  test(`never-accepted ${mode} audio revives only after confirmed cleanup with immutable payload and a fresh storage path`, async () => {
    const db = await setup();
    try {
      const take = (await start(db, 1, mode)).rows[0];
      const reserve = (bytes = 1000, sha = "a".repeat(64)) =>
        db.query<any>(
          "select * from reserve_take_recording($1,$2,$3,$4,$5,$6,$7)",
          ["a", "s", "t", take.id, bytes, 30000, sha],
        );
      const old = (await reserve()).rows[0];
      const upload =
        (await db.query<any>("select * from begin_recording($1)", [old.id]))
          .rows[0];
      await db.exec(
        "update recording_files set created_at=now()-interval '25 hours',lease_until=now()-interval '1 second'",
      );
      const cleanup =
        (await db.query<any>("select * from claim_recording_cleanup()"))
          .rows[0];
      assert.equal((await reserve()).rows[0].state, "deleting");
      await db.query("select complete_recording_delete($1,$2)", [
        old.id,
        cleanup.lease,
      ]);
      await assert.rejects(reserve(1001), /recording-conflict/);
      await assert.rejects(reserve(1000, "b".repeat(64)), /recording-conflict/);
      await db.exec("update recording_budget set capacity_bytes=1000");
      await assert.rejects(reserve(), /storage-limit/);
      assert.equal(
        (await db.query<any>("select stored_bytes from recording_budget"))
          .rows[0].stored_bytes,
        0,
      );
      assert.equal(
        (await db.query<any>("select * from recording_files")).rows[0].id,
        old.id,
      );
      await db.exec("update recording_budget set capacity_bytes=1000000000");
      const retries = await Promise.all([reserve(), reserve()]);
      const revived = retries[0].rows[0];
      assert.equal(retries[1].rows[0].id, revived.id);
      assert.equal(revived.state, "pending");
      assert.notEqual(revived.id, old.id);
      assert.equal(revived.take_id, take.id);
      assert.equal(revived.sha256, old.sha256);
      assert.equal(revived.accepted_at, null);
      assert.equal(revived.deleted_at, null);
      assert.equal((await reserve()).rows[0].id, revived.id);
      assert.equal(
        (await db.query<any>("select stored_bytes from recording_budget"))
          .rows[0].stored_bytes,
        1000,
      );
      assert.equal(
        (await db.query<any>("select * from read_aloud_takes")).rows.length,
        1,
      );
      await assert.rejects(
        db.query("select complete_recording_delete($1,$2)", [
          old.id,
          cleanup.lease,
        ]),
      );
      await assert.rejects(
        db.query("select * from finish_recording($1,$2)", [
          old.id,
          upload.lease,
        ]),
      );
      assert.equal(
        (await db.query<any>("select stored_bytes from recording_budget"))
          .rows[0].stored_bytes,
        1000,
      );
      assert.equal(
        (await db.query("select * from claim_recording_cleanup()")).rows.length,
        0,
      );
      const lease =
        (await db.query<any>("select * from begin_recording($1)", [revived.id]))
          .rows[0];
      await db.query("select * from finish_recording($1,$2)", [
        revived.id,
        lease.lease,
      ]);
      await db.exec(
        "update recording_files set expires_at=now()-interval '1 day'",
      );
      const expired =
        (await db.query<any>("select * from claim_recording_cleanup()"))
          .rows[0];
      await db.query("select complete_recording_delete($1,$2)", [
        revived.id,
        expired.lease,
      ]);
      const tombstone = (await reserve()).rows[0];
      assert.equal(tombstone.state, "deleted");
      assert.equal(tombstone.id, revived.id);
      assert.ok(tombstone.accepted_at);
      assert.equal(
        (await db.query<any>("select stored_bytes from recording_budget"))
          .rows[0].stored_bytes,
        0,
      );
    } finally {
      await db.close();
    }
  });
}
