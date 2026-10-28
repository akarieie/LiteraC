import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { inspectAudio } from "../functions/recording-gateway/mp4.ts";

// Removing track/duration/box validation must allow these rejected payloads.
import { audio, box, concat } from "./fixtures.ts";

test("rejects real long AAC after movie/media headers are forged shorter", () => {
  const bytes = new Uint8Array(
    Buffer.from(
      readFileSync(
        new URL("./media/silence-181s.b64", import.meta.url),
        "utf8",
      ),
      "base64",
    ),
  );
  const view = new DataView(bytes.buffer);
  const types = new TextDecoder("latin1").decode(bytes);
  for (const type of ["mvhd", "mdhd", "tkhd"]) {
    const start = types.indexOf(type) + 4;
    const scale = type === "tkhd" ? 1000 : view.getUint32(start + 12);
    view.setUint32(start + (type === "tkhd" ? 20 : 16), scale * 30);
  }
  assert.throws(() => inspectAudio(bytes));
});
test("accepts real encoded mono AAC M4A with encoder priming", () => {
  const bytes = new Uint8Array(
    Buffer.from(
      readFileSync(new URL("./media/silence-1s.b64", import.meta.url), "utf8"),
      "base64",
    ),
  );
  assert.equal(inspectAudio(bytes).durationMs, 1064);
});

test("accepts bounded audio and boundary duration", () => {
  assert.equal(inspectAudio(audio()).durationMs, 30000);
  assert.equal(inspectAudio(audio(180)).durationMs, 180000);
});
test("rejects zero, excessive, video, fragmented and malformed media", () => {
  for (
    const bytes of [
      audio(0),
      audio(181),
      audio(1, "vide"),
      concat(audio(), box("moof")),
      new Uint8Array(100),
      audio().slice(0, -2),
    ]
  ) {
    assert.throws(() => inspectAudio(bytes));
  }
});
test("rejects oversized payloads before inspecting their metadata", () => {
  assert.throws(() => inspectAudio(new Uint8Array(2000001)));
});

test("rejects long AAC even if headers and sample timestamps are compressed together", () => {
  const bytes = new Uint8Array(
    Buffer.from(
      readFileSync(
        new URL("./media/silence-181s.b64", import.meta.url),
        "utf8",
      ),
      "base64",
    ),
  );
  const view = new DataView(bytes.buffer),
    text = new TextDecoder("latin1").decode(bytes);
  const stts = text.indexOf("stts") + 4,
    mdhd = text.indexOf("mdhd") + 4,
    mvhd = text.indexOf("mvhd") + 4,
    tkhd = text.indexOf("tkhd") + 4;
  let ticks = 0;
  for (let i = 0; i < view.getUint32(stts + 4); i++) {
    const count = view.getUint32(stts + 8 + i * 8),
      delta = Math.max(1, Math.floor(view.getUint32(stts + 12 + i * 8) / 7));
    view.setUint32(stts + 12 + i * 8, delta);
    ticks += count * delta;
  }
  view.setUint32(mdhd + 16, ticks);
  const movieTicks = Math.round(
    ticks * view.getUint32(mvhd + 12) / view.getUint32(mdhd + 12),
  );
  view.setUint32(mvhd + 16, movieTicks);
  view.setUint32(tkhd + 20, movieTicks);
  assert.throws(() => inspectAudio(bytes));
});
