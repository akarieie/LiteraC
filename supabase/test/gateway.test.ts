import { test } from "node:test";
import { setImmediate as tick } from "node:timers/promises";
import assert from "node:assert/strict";
import {
  createGateway,
  type Dependencies,
  type Recording,
} from "../functions/recording-gateway/gateway.ts";
import { audio } from "./fixtures.ts";

function fixture() {
  let row: Recording | null = null;
  let object: Uint8Array | null = null;
  let role = "student";
  let uid = "student";
  let allowed = true;
  let deleted = false;
  let failDelete = false;
  let calls = 0;
  let stored = 0;
  const deps: Dependencies = {
    verify: async (token) => {
      if (token !== "valid") throw Error("invalid-token");
      return { uid };
    },
    access: async () => {
      if (!allowed) throw Error("forbidden");
      return { studentId: "student", teacherId: "teacher", role };
    },
    reserve: async (data) => {
      if (row && row.sha256 !== data.sha256) throw Error("recording-conflict");
      row ??= {
        ...data,
        id: "00000000-0000-0000-0000-000000000001",
        state: "pending",
        lease: null,
        accepted_at: null,
        expires_at: null,
      };
      return row;
    },
    begin: async () => {
      row = { ...row!, state: "uploading", lease: "lease" };
      return row;
    },
    finish: async () => {
      row = {
        ...row!,
        state: "accepted",
        accepted_at: new Date().toISOString(),
        expires_at: new Date(Date.now() + 30 * 86400000).toISOString(),
      };
      return row;
    },
    find: async () => row,
    put: async (_row, bytes) => {
      calls++;
      if (object) return false;
      object = bytes;
      return true;
    },
    get: async () => {
      calls++;
      if (!object) throw Error("storage-unavailable");
      return object;
    },
    meter: async () => {},
    claimCleanup: async () => row ? [row] : [],
    remove: async () => {
      if (failDelete) throw Error("storage-unavailable");
      object = null;
    },
    completeDelete: async () => {
      deleted = true;
    },
    cleanupSecret: "test-cleanup-secret",
    usage: async () => ({
      stored_bytes: stored,
      capacity_bytes: 100,
      egress_bytes: 0,
      egress_capacity_bytes: 100,
      egress_month: new Date().toISOString().slice(0, 7) + "-01",
    }),
  };
  const handle = createGateway(deps);
  const request = (action: string, bytes?: Uint8Array, token = "valid") =>
    handle(
      new Request(
        `https://test/gateway?action=${action}&assignment=assignment`,
        {
          method: action === "status" ? "GET" : "POST",
          headers: {
            authorization: `Bearer ${token}`,
            "content-type": "audio/mp4",
          },
          body: bytes,
        },
      ),
    );
  return {
    deps,
    request,
    handle,
    setUser: (id: string, r: string) => {
      uid = id;
      role = r;
    },
    deny: () => {
      allowed = false;
    },
    calls: () => calls,
    setStored: (n: number) => {
      stored = n;
    },
    failDelete: () => {
      failDelete = true;
    },
    deleted: () => deleted,
    expire: () => {
      row!.expires_at = new Date(0).toISOString();
    },
  };
}
test("rejects invalid users and other students/teachers before touching storage", async () => {
  const f = fixture();
  assert.equal((await f.request("upload", audio(), "bad")).status, 401);
  f.setUser("stranger", "student");
  assert.equal((await f.request("upload", audio())).status, 403);
  f.setUser("teacher", "teacher");
  assert.equal((await f.request("upload", audio())).status, 403);
  f.deny();
  assert.equal((await f.request("download")).status, 403);
  assert.equal(f.calls(), 0);
});
test("cleanup uses bounded concurrent workers rather than a serial over-budget batch", async () => {
  const f = fixture();
  let active = 0, max = 0, completed = 0;
  f.deps.claimCleanup = async () =>
    Array.from(
      { length: 20 },
      (_, i) => ({ id: String(i), lease: "lease" } as Recording),
    );
  f.deps.remove = async () => {
    active++;
    max = Math.max(max, active);
    await tick();
    active--;
  };
  f.deps.completeDelete = async () => {
    await tick();
    completed++;
  };
  const response = await createGateway(f.deps)(
    new Request("https://test?action=cleanup", {
      method: "POST",
      headers: { "x-cleanup-secret": "test-cleanup-secret" },
    }),
  );
  assert.equal(response.status, 200);
  assert.equal(completed, 20);
  assert.ok(max >= 2 && max <= 10, `concurrency ${max}`);
});
test("uploads final once, reconciles identical retry, rejects replacement and returns private bytes to assigned teacher", async () => {
  const f = fixture();
  const first = await f.request("upload", audio());
  assert.equal(first.status, 200);
  assert.equal((await first.json()).state, "accepted");
  assert.equal((await f.request("upload", audio())).status, 200);
  assert.equal(f.calls(), 1);
  assert.equal((await f.request("upload", audio(31))).status, 409);
  f.setUser("teacher", "teacher");
  const response = await f.request("download");
  assert.deepEqual(new Uint8Array(await response.arrayBuffer()), audio());
  assert.equal(response.headers.get("cache-control"), "no-store");
  f.setUser("stranger", "teacher");
  assert.equal((await f.request("status")).status, 403);
});
test("expired recordings cannot play and advertise expiry without extending retention", async () => {
  const f = fixture();
  await f.request("upload", audio());
  f.expire();
  assert.equal((await f.request("download")).status, 410);
  const data = await (await f.request("status")).json();
  assert.equal(data.expiringSoon, true);
});
test("body limit is checked even without Content-Length", async () => {
  const f = fixture();
  assert.equal(
    (await f.request("upload", new Uint8Array(2000001))).status,
    413,
  );
  assert.equal((await f.request("upload", audio(181))).status, 400);
  assert.equal(f.calls(), 0);
});
test("cleanup authenticates separately and never frees storage after failed deletion", async () => {
  const f = fixture();
  await f.request("upload", audio());
  assert.equal((await f.request("cleanup")).status, 401);
  f.failDelete();
  const response = await f.handle(
    new Request("https://test/gateway?action=cleanup", {
      method: "POST",
      headers: { "x-cleanup-secret": "test-cleanup-secret" },
    }),
  );
  assert.equal(response.status, 200);
  assert.equal((await response.json()).failed, 1);
  assert.equal(f.deleted(), false);
});
test("receipt exposes storage warnings at the planned thresholds", async () => {
  const f = fixture();
  await f.request("upload", audio());
  for (
    const [stored, level] of [[69, "normal"], [70, "warning"], [85, "urgent"], [
      90,
      "blocked",
    ]] as const
  ) {
    f.setStored(stored);
    assert.equal(
      (await (await f.request("status")).json()).usage.storage,
      level,
    );
  }
});
test("read aloud actions use verified assignment mode and enforce roles, request limits and take UUIDs", async () => {
  const f = fixture();
  f.deps.access = async () => ({
    studentId: "student",
    teacherId: "teacher",
    role: "student",
    readAloudMode: "assessed",
  });
  const contexts: any[] = [];
  f.deps.readAloud = async (action, context, body) => {
    contexts.push({ action, context, body });
    return { id: "00000000-0000-4000-8000-000000000001", receipt: null };
  };
  const req = (action: string, body: unknown) =>
    f.handle(
      new Request(`https://test?action=${action}&assignment=assignment`, {
        method: "POST",
        headers: {
          authorization: "Bearer valid",
          "content-type": "application/json",
        },
        body: JSON.stringify(body),
      }),
    );
  const requestId = "00000000-0000-4000-8000-000000000002";
  assert.equal(
    (await req("start", { requestId, role: "teacher", mode: "practice" }))
      .status,
    200,
  );
  assert.equal(contexts[0].context.mode, "assessed");
  assert.equal(contexts[0].context.studentId, "student");
  assert.equal((await req("grant-retry", { requestId })).status, 403);
  assert.equal(
    (await req("review", { takeId: requestId, feedback: "Nice" })).status,
    403,
  );
  assert.equal((await req("start", { requestId: "bad" })).status, 400);
  assert.equal((await req("sync-takes", { takes: [] })).status, 409);
  assert.equal(
    (await f.handle(
      new Request("https://test?action=status&assignment=assignment&take=bad", {
        headers: { authorization: "Bearer valid" },
      }),
    )).status,
    400,
  );
  assert.equal((await f.request("upload", audio())).status, 409);
});
test("JSON histories enforce body, event, timestamp and feedback bounds before persistence", async () => {
  const f = fixture();
  f.deps.access = async () => ({
    studentId: "student",
    teacherId: "teacher",
    role: "student",
    readAloudMode: "practice",
  });
  const req = (action: string, b: any) =>
    f.handle(
      new Request(`https://test?action=${action}&assignment=assignment`, {
        method: "POST",
        headers: {
          authorization: "Bearer valid",
          "content-type": "application/json",
        },
        body: JSON.stringify(b),
      }),
    );
  assert.equal(
    (await req("sync-takes", { takes: Array(21).fill({}) })).status,
    409,
  );
  assert.equal(
    (await req("start", {
      requestId: "00000000-0000-4000-8000-000000000001",
      deviceStartedAt: "yesterday",
    })).status,
    400,
  );
  assert.equal(
    (await req("transition", {
      takeId: "00000000-0000-4000-8000-000000000001",
      sequence: 65,
      state: "received",
    })).status,
    400,
  );
  assert.equal(
    (await req("sync-takes", { takes: [], padding: "x".repeat(262144) }))
      .status,
    413,
  );
  assert.equal(
    (await f.handle(
      new Request("https://test?action=start&assignment=assignment", {
        method: "POST",
        headers: {
          authorization: "Bearer valid",
          "content-type": "application/json",
        },
        body: "not JSON",
      }),
    )).status,
    400,
  );
});
test("one consistent usage snapshot hydrates all take receipts without per-take database reads", async () => {
  const f = fixture();
  await f.request("upload", audio());
  const row = await f.deps.find("assignment");
  f.deps.access = async () => ({
    studentId: "student",
    teacherId: "teacher",
    role: "student",
    readAloudMode: "assessed",
  });
  f.deps.readAloud = async () => ({
    takes: [{ id: "one", receipt: row }, { id: "two", receipt: row }],
    legacyReceipt: row,
  });
  let reads = 0;
  const usage = f.deps.usage;
  f.deps.usage = async () => {
    reads++;
    return await usage();
  };
  const r = await f.handle(
    new Request("https://test?action=takes&assignment=assignment", {
      headers: { authorization: "Bearer valid" },
    }),
  );
  assert.equal(r.status, 200);
  assert.equal(reads, 1);
});
