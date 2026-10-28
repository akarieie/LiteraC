export function box(type: string, ...parts: Uint8Array[]) {
  const length = 8 + parts.reduce((n, p) => n + p.length, 0),
    data = new Uint8Array(length);
  new DataView(data.buffer).setUint32(0, length);
  data.set(new TextEncoder().encode(type), 4);
  let offset = 8;
  for (const p of parts) {
    data.set(p, offset);
    offset += p.length;
  }
  return data;
}
export function concat(...items: Uint8Array[]) {
  const r = new Uint8Array(items.reduce((n, p) => n + p.length, 0));
  let o = 0;
  for (const p of items) {
    r.set(p, o);
    o += p.length;
  }
  return r;
}
function fields(length: number, values: Record<number, number>) {
  const b = new Uint8Array(length), v = new DataView(b.buffer);
  for (const [offset, value] of Object.entries(values)) {
    v.setUint32(Number(offset), value);
  }
  return b;
}
export function audio(seconds = 30, handler = "soun") {
  const ticks = Math.round(seconds * 16000),
    count = Math.max(1, Math.ceil(ticks / 1024)),
    tail = ticks - (count - 1) * 1024;
  const movie = fields(100, { 12: 1000, 16: seconds * 1000 }),
    media = fields(24, { 12: 16000, 16: ticks }),
    track = fields(84, { 12: 1, 20: seconds * 1000 });
  const hdlr = new Uint8Array(24);
  hdlr.set(new TextEncoder().encode(handler), 8);
  const codec = fields(28, { 24: 16000 * 65536 }),
    cv = new DataView(codec.buffer);
  cv.setUint16(6, 1);
  cv.setUint16(16, 1);
  cv.setUint16(18, 16);
  const decoder = [
    4,
    17,
    0x40,
    0x15,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    5,
    2,
    0x14,
    0x08,
  ];
  const esds = box(
    "esds",
    new Uint8Array([0, 0, 0, 0, 3, 25, 0, 1, 0, ...decoder, 6, 1, 2]),
  );
  const ftyp = box("ftyp", new TextEncoder().encode("M4A \0\0\0\0M4A "));
  function moov(offset: number) {
    const time = count === 1
      ? fields(16, { 4: 1, 8: 1, 12: tail })
      : fields(24, { 4: 2, 8: count - 1, 12: 1024, 16: 1, 20: tail });
    const stbl = box(
      "stbl",
      box("stsd", fields(8, { 4: 1 }), box("mp4a", codec, esds)),
      box("stts", time),
      box("stsz", fields(12, { 4: 1, 8: count })),
      box("stsc", fields(20, { 4: 1, 8: 1, 12: count, 16: 1 })),
      box("stco", fields(12, { 4: 1, 8: offset })),
    );
    return box(
      "moov",
      box("mvhd", movie),
      box(
        "trak",
        box("tkhd", track),
        box("mdia", box("mdhd", media), box("hdlr", hdlr), box("minf", stbl)),
      ),
    );
  }
  const offset = ftyp.length + moov(0).length + 8;
  return concat(ftyp, moov(offset), box("mdat", new Uint8Array(count)));
}
