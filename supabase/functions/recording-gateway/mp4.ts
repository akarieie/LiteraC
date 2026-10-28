// Bounded, unfragmented AAC/M4A container validation, not a speaker/codec proof.
type Box = { type: string; start: number; end: number };
export function inspectAudio(bytes: Uint8Array): { durationMs: number } {
  const invalid = (): never => {
    throw Error("invalid-audio");
  };
  if (bytes.length < 32 || bytes.length > 2_000_000) invalid();
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const text = (start: number, length: number) =>
    new TextDecoder().decode(bytes.subarray(start, start + length));
  function boxes(start: number, end: number): Box[] {
    const result: Box[] = [];
    while (start < end) {
      if (end - start < 8) invalid();
      const size = view.getUint32(start);
      if (size < 8 || size > end - start) invalid();
      result.push({
        type: text(start + 4, 4),
        start: start + 8,
        end: start + size,
      });
      start += size;
    }
    return result;
  }
  function only(items: Box[], name: string): Box {
    const found = items.filter((b) => b.type === name);
    if (found.length !== 1) invalid();
    return found[0];
  }
  function timing(b: Box, kind: "movie" | "media" | "track") {
    const version = bytes[b.start];
    if (version !== 0 && version !== 1) invalid();
    const minimum = kind === "movie"
      ? (version ? 112 : 100)
      : kind === "track"
      ? (version ? 96 : 84)
      : (version ? 36 : 24);
    if (b.end - b.start < minimum) invalid();
    const offset = kind === "track" ? (version ? 28 : 20) : (version ? 20 : 12),
      scale = kind === "track" ? 0 : view.getUint32(b.start + offset);
    const pos = b.start + offset + (kind === "track" ? 0 : 4),
      ticks = version ? Number(view.getBigUint64(pos)) : view.getUint32(pos);
    if (
      !Number.isSafeInteger(ticks) || ticks <= 0 || kind !== "track" && !scale
    ) invalid();
    return { ticks, scale };
  }
  const top = boxes(0, bytes.length);
  if (top.some((b) => b.type === "moof")) invalid();
  const ftyp = only(top, "ftyp");
  if (
    ftyp.end - ftyp.start < 8 ||
    !["M4A ", "isom", "mp42", "mp41"].includes(text(ftyp.start, 4))
  ) invalid();
  const mdat = only(top, "mdat");
  if (mdat.start === mdat.end) invalid();
  const moov = only(top, "moov"), movie = boxes(moov.start, moov.end);
  if (movie.some((b) => b.type === "mvex")) invalid();
  const movieTime = timing(only(movie, "mvhd"), "movie"),
    track = only(movie, "trak"),
    trackParts = boxes(track.start, track.end);
  const trackTime = timing(only(trackParts, "tkhd"), "track"),
    mdia = only(trackParts, "mdia"),
    media = boxes(mdia.start, mdia.end);
  const mediaTime = timing(only(media, "mdhd"), "media"),
    handler = only(media, "hdlr");
  if (
    handler.end - handler.start < 24 || text(handler.start + 8, 4) !== "soun"
  ) invalid();
  const minf = only(media, "minf"),
    stbl = only(boxes(minf.start, minf.end), "stbl"),
    tables = boxes(stbl.start, stbl.end),
    stsd = only(tables, "stsd");
  if (stsd.end - stsd.start < 8 || view.getUint32(stsd.start + 4) !== 1) {
    invalid();
  }
  const codec = only(boxes(stsd.start + 8, stsd.end), "mp4a");
  if (
    codec.end - codec.start < 28 || view.getUint16(codec.start + 6) !== 1 ||
    view.getUint16(codec.start + 8) !== 0 ||
    ![1, 2].includes(view.getUint16(codec.start + 16)) ||
    view.getUint32(codec.start + 24) === 0
  ) invalid();
  const esds = only(boxes(codec.start + 28, codec.end), "esds");
  if (esds.end - esds.start < 4) invalid();
  function descriptors(start: number, end: number) {
    const result: { tag: number; start: number; end: number }[] = [];
    while (start < end) {
      const tag = bytes[start++];
      let length = 0, finished = false;
      for (let i = 0; i < 4; i++) {
        if (start >= end) invalid();
        const b = bytes[start++];
        length = length * 128 + (b & 127);
        if (!(b & 128)) {
          finished = true;
          break;
        }
      }
      if (!finished || length > end - start) invalid();
      result.push({ tag, start, end: start + length });
      start += length;
    }
    return result;
  }
  function descriptor(start: number, end: number, tag: number) {
    const found = descriptors(start, end).filter((d) => d.tag === tag);
    if (found.length !== 1) invalid();
    return found[0];
  }
  const es = descriptor(esds.start + 4, esds.end, 3);
  if (es.end - es.start < 3 || bytes[es.start + 2] !== 0) invalid();
  const decoder = descriptor(es.start + 3, es.end, 4);
  if (
    decoder.end - decoder.start < 13 || bytes[decoder.start] !== 0x40 ||
    bytes[decoder.start + 1] >> 2 !== 5
  ) invalid();
  const asc = descriptor(decoder.start + 13, decoder.end, 5);
  let bit = asc.start * 8;
  function bits(count: number) {
    if (bit + count > asc.end * 8) invalid();
    let n = 0;
    for (let i = 0; i < count; i++) {
      n = n * 2 + ((bytes[bit >> 3] >> (7 - (bit & 7))) & 1);
      bit++;
    }
    return n;
  }
  if (bits(5) !== 2) invalid(); // Deliberately AAC-LC only, matching the future recorder.
  const rateIndex = bits(4),
    rates = [
      96000,
      88200,
      64000,
      48000,
      44100,
      32000,
      24000,
      22050,
      16000,
      12000,
      11025,
      8000,
      7350,
    ];
  const rate = rateIndex === 15 ? bits(24) : rates[rateIndex];
  if (
    !rate || bits(4) !== view.getUint16(codec.start + 16) ||
    rate !== view.getUint32(codec.start + 24) / 65536
  ) invalid();
  const frameSamples = bits(1) ? 960 : 1024;
  if (bits(1) !== 0 || bits(1) !== 0) invalid();
  const stsz = only(tables, "stsz");
  if (stsz.end - stsz.start < 12) invalid();
  const fixedSize = view.getUint32(stsz.start + 4),
    sampleCount = view.getUint32(stsz.start + 8);
  if (
    !sampleCount || sampleCount > bytes.length ||
    stsz.end - stsz.start !== 12 + (fixedSize ? 0 : sampleCount * 4)
  ) invalid();
  const sizes: number[] = [];
  for (let i = 0; i < sampleCount; i++) {
    const n = fixedSize || view.getUint32(stsz.start + 12 + i * 4);
    if (!n || n > bytes.length) invalid();
    sizes.push(n);
  }
  const stts = only(tables, "stts");
  if (stts.end - stts.start < 8) invalid();
  const entries = view.getUint32(stts.start + 4);
  if (
    !entries || entries > sampleCount ||
    stts.end - stts.start !== 8 + entries * 8
  ) invalid();
  let samples = 0, ticks = 0, maxDelta = 0;
  for (let i = 0; i < entries; i++) {
    const count = view.getUint32(stts.start + 8 + i * 8),
      delta = view.getUint32(stts.start + 12 + i * 8);
    if (!count || !delta) invalid();
    samples += count;
    ticks += count * delta;
    maxDelta = Math.max(maxDelta, delta);
  }
  if (samples !== sampleCount || !Number.isSafeInteger(ticks)) invalid();
  const sampleMs = ticks * 1000 / mediaTime.scale,
    mediaMs = mediaTime.ticks * 1000 / mediaTime.scale,
    movieMs = movieTime.ticks * 1000 / movieTime.scale,
    trackMs = trackTime.ticks * 1000 / movieTime.scale;
  // Check AAC access-unit count against decoder config too: shortening every
  // timestamp must not hide a long encoded stream. Allow one partial tail frame.
  if (
    Math.abs(sampleMs - sampleCount * frameSamples * 1000 / rate) >
      frameSamples * 1000 / rate + 2
  ) invalid();
  // Allow encoder priming/trailing padding, not materially shorter headers.
  const tolerance = 2 * maxDelta * 1000 / mediaTime.scale + 2;
  if (
    Math.max(sampleMs, mediaMs, movieMs, trackMs) > 180000 ||
    Math.abs(sampleMs - mediaMs) > 1 ||
    Math.abs(sampleMs - movieMs) > tolerance ||
    Math.abs(sampleMs - trackMs) > tolerance
  ) invalid();
  const offsetBoxes = tables.filter((b) =>
    b.type === "stco" || b.type === "co64"
  );
  if (offsetBoxes.length !== 1) invalid();
  const offsets = offsetBoxes[0], width = offsets.type === "co64" ? 8 : 4;
  if (offsets.end - offsets.start < 8) invalid();
  const chunks = view.getUint32(offsets.start + 4);
  if (
    !chunks || chunks > sampleCount ||
    offsets.end - offsets.start !== 8 + chunks * width
  ) invalid();
  const stsc = only(tables, "stsc");
  if (stsc.end - stsc.start < 8) invalid();
  const runs = view.getUint32(stsc.start + 4);
  if (!runs || runs > chunks || stsc.end - stsc.start !== 8 + runs * 12) {
    invalid();
  }
  const mappings: { first: number; count: number }[] = [];
  for (let i = 0; i < runs; i++) {
    const first = view.getUint32(stsc.start + 8 + i * 12),
      count = view.getUint32(stsc.start + 12 + i * 12),
      description = view.getUint32(stsc.start + 16 + i * 12);
    if (
      !count || description !== 1 || first > chunks ||
      (i === 0 ? first !== 1 : first <= mappings[i - 1].first)
    ) invalid();
    mappings.push({ first, count });
  }
  let sample = 0, run = 0, previousEnd = mdat.start;
  for (let i = 1; i <= chunks; i++) {
    while (run + 1 < mappings.length && mappings[run + 1].first <= i) run++;
    const offset = width === 4
      ? view.getUint32(offsets.start + 8 + (i - 1) * width)
      : Number(view.getBigUint64(offsets.start + 8 + (i - 1) * width));
    if (!Number.isSafeInteger(offset) || offset < previousEnd) invalid();
    let end = offset;
    const count = mappings[run].count;
    if (count > sampleCount - sample) invalid();
    for (let j = 0; j < count; j++) end += sizes[sample++];
    if (end > mdat.end) invalid();
    previousEnd = end;
  }
  if (sample !== sampleCount) invalid();
  return {
    durationMs: Math.ceil(Math.max(sampleMs, mediaMs, movieMs, trackMs)),
  };
}
