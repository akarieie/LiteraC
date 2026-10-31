import type { TakeAction, TakeContext } from "./read_aloud.ts";
/** All identities and mode in c came from the verified Firestore access result. */
export function readAloudBackend(
  rpc: (name: string, body: unknown) => Promise<any>,
) {
  return async (action: TakeAction, c: TakeContext, b: any) => {
    const identity = {
      p_assignment: c.assignmentId,
      p_student: c.studentId,
      p_teacher: c.teacherId,
    };
    const scope = { ...identity, p_mode: c.mode };
    const history = () => rpc("read_aloud_history", scope);
    if (action === "start") {
      const rows = await rpc("start_read_aloud", {
        ...scope,
        p_request: b.requestId,
        p_device: b.deviceStartedAt ?? null,
      });
      const h = await history();
      return h.takes.find((t: any) => t.id === rows[0].id);
    }
    if (action === "sync-takes") {
      await rpc("sync_read_aloud_takes", { ...scope, p_takes: b.takes });
    }
    if (action === "transition") {
      await rpc("transition_read_aloud", {
        p_assignment: c.assignmentId,
        p_student: c.studentId,
        p_take: b.takeId,
        p_sequence: b.sequence,
        p_state: b.state,
        p_device: b.deviceAt ?? null,
      });
    }
    if (action === "grant-retry") {
      await rpc("ensure_read_aloud", scope);
      await rpc("grant_read_aloud_retry", {
        ...identity,
        p_request: b.requestId,
      });
    }
    if (action === "review") {
      await rpc("review_read_aloud", {
        p_assignment: c.assignmentId,
        p_teacher: c.teacherId,
        p_take: b.takeId,
        p_feedback: b.feedback,
      });
    }
    return await history();
  };
}
