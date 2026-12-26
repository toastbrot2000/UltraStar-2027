// Unpacks a WOFF2 font to TTF, because the game's FreeType has no Brotli support.
// Usage: bun dists/woff2-to-ttf.mjs in.woff2 out.ttf
import {readFileSync, writeFileSync} from 'fs';
import {brotliDecompressSync} from 'zlib';

const TAGS = ('cmap head hhea hmtx maxp name OS/2 post cvt  fpgm glyf loca prep CFF  VORG EBDT EBLC gasp hdmx kern LTSH PCLT VDMX vhea vmtx BASE GDEF ' +
  'GPOS GSUB EBSC JSTF MATH CBDT CBLC COLR CPAL SVG  sbix acnt avar bdat bloc bsln cvar fdsc feat fmtx fvar gvar hsty just lcar mort morx opbd prop trak Zapf Silf Glat Gloc Feat Sill').match(/.{4} ?/g).map(t => t.slice(0, 4));

class Reader {
  constructor(b, p = 0) { this.b = b; this.p = p; }
  u8() { return this.b[this.p++]; }
  u16() { this.p += 2; return this.b.readUInt16BE(this.p - 2); }
  i16() { this.p += 2; return this.b.readInt16BE(this.p - 2); }
  u32() { this.p += 4; return this.b.readUInt32BE(this.p - 4); }
  bytes(n) { this.p += n; return this.b.subarray(this.p - n, this.p); }
  base128() { let v = 0, c; do { c = this.u8(); v = v * 128 + (c & 127); } while (c & 128); return v; }
  u255() { const c = this.u8(); return c == 253 ? this.u16() : c == 255 ? this.u8() + 253 : c == 254 ? this.u8() + 506 : c; }
}

const src = readFileSync(process.argv[2]), r = new Reader(src);
if (r.u32() != 0x774F4632) throw Error('not a WOFF2 file');
const flavor = r.u32(); r.u32();
const count = r.u16(); r.u16(); r.u32();
const packed = r.u32(); r.p = 48;
const tables = [];
for (let i = 0; i < count; i++) {
  const f = r.u8(), tag = (f & 63) == 63 ? r.bytes(4).toString('latin1') : TAGS[f & 63], version = f >> 6;
  const size = r.base128(), transformed = tag == 'glyf' || tag == 'loca' ? version != 3 : version != 0;
  tables.push({tag, size, transformed, stored: transformed ? r.base128() : size});
}
const data = brotliDecompressSync(src.subarray(r.p, r.p + packed));
let pos = 0;
for (const t of tables) { t.data = data.subarray(pos, pos + t.stored); pos += t.stored; }
const table = tag => tables.find(t => t.tag == tag);

const i16 = v => { const b = Buffer.alloc(2); b.writeInt16BE(v); return b; };
const u16 = v => { const b = Buffer.alloc(2); b.writeUInt16BE(v); return b; };
const xMins = [];

function rebuildGlyf() {
  const h = new Reader(table('glyf').data); h.u16();
  const options = h.u16(), n = h.u16(), indexFormat = h.u16(), sizes = Array.from({length: 7}, () => h.u32());
  const [contours, points, flags, glyphs, composites, boxes, instructions] = sizes.map(s => new Reader(h.bytes(s)));
  const bitmap = boxes.bytes(((n + 31) >> 5) << 2), overlap = options & 1 ? h.bytes((n + 7) >> 3) : null;
  const out = [], offsets = [0]; let at = 0;
  for (let g = 0; g < n; g++) {
    const c = contours.i16(), hasBox = bitmap[g >> 3] & (128 >> (g & 7)); let parts = [];
    if (c == 0) { xMins.push(0); }
    else if (c == -1) {
      const start = composites.p; let f, code = false;
      do { f = composites.u16(); composites.u16(); composites.p += f & 1 ? 4 : 2; composites.p += f & 8 ? 2 : f & 64 ? 4 : f & 128 ? 8 : 0; code ||= !!(f & 256); } while (f & 32);
      const body = composites.b.subarray(start, composites.p), box = boxes.bytes(8);
      parts = [i16(-1), box, body]; xMins.push(box.readInt16BE(0));
      if (code) { const len = glyphs.u255(); parts.push(u16(len), instructions.bytes(len)); }
    } else {
      const ends = []; let total = 0;
      for (let i = 0; i < c; i++) { total += points.u255(); ends.push(u16(total - 1)); }
      const fl = [], xs = [], ys = []; let x = 0, y = 0, x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9;
      for (let i = 0; i < total; i++) {
        const raw = flags.u8(), f = raw & 127, sign = (b, v) => b & 1 ? v : -v; let dx, dy;
        if (f < 10) { dx = 0; dy = sign(f, ((f & 14) << 7) + glyphs.u8()); }
        else if (f < 20) { dx = sign(f, (((f - 10) & 14) << 7) + glyphs.u8()); dy = 0; }
        else if (f < 84) { const b0 = f - 20, b1 = glyphs.u8(); dx = sign(f, 1 + (b0 & 48) + (b1 >> 4)); dy = sign(f >> 1, 1 + ((b0 & 12) << 2) + (b1 & 15)); }
        else if (f < 120) { const b0 = f - 84; dx = sign(f, 1 + (Math.floor(b0 / 12) << 8) + glyphs.u8()); dy = sign(f >> 1, 1 + (((b0 % 12) >> 2) << 8) + glyphs.u8()); }
        else if (f < 124) { const a = glyphs.u8(), b = glyphs.u8(), d = glyphs.u8(); dx = sign(f, (a << 4) + (b >> 4)); dy = sign(f >> 1, ((b & 15) << 8) + d); }
        else { dx = sign(f, glyphs.u16()); dy = sign(f >> 1, glyphs.u16()); }
        x += dx; y += dy; x0 = Math.min(x0, x); x1 = Math.max(x1, x); y0 = Math.min(y0, y); y1 = Math.max(y1, y);
        let o = raw & 128 ? 0 : 1;
        if (i == 0 && overlap && overlap[g >> 3] & (128 >> (g & 7))) o |= 64;
        if (dx == 0) o |= 16; else if (Math.abs(dx) < 256) { o |= 2 | (dx > 0 ? 16 : 0); xs.push(Buffer.from([Math.abs(dx)])); } else xs.push(i16(dx));
        if (dy == 0) o |= 32; else if (Math.abs(dy) < 256) { o |= 4 | (dy > 0 ? 32 : 0); ys.push(Buffer.from([Math.abs(dy)])); } else ys.push(i16(dy));
        fl.push(o);
      }
      const len = glyphs.u255(), box = hasBox ? boxes.bytes(8) : Buffer.concat([x0, y0, x1, y1].map(i16));
      xMins.push(box.readInt16BE(0));
      parts = [i16(c), box, ...ends, u16(len), instructions.bytes(len), Buffer.from(fl), ...xs, ...ys];
    }
    let glyph = Buffer.concat(parts); glyph = Buffer.concat([glyph, Buffer.alloc(-glyph.length & 3)]);
    out.push(glyph); offsets.push(at += glyph.length);
  }
  table('glyf').data = Buffer.concat(out);
  const loca = Buffer.alloc((n + 1) * (indexFormat ? 4 : 2)), long = at > 131070 || indexFormat;
  if (long && !indexFormat) throw Error('loca format too small');
  offsets.forEach((o, i) => indexFormat ? loca.writeUInt32BE(o, i * 4) : loca.writeUInt16BE(o / 2, i * 2));
  table('loca').data = loca;
}

function rebuildHmtx() {
  const t = table('hmtx'), m = new Reader(t.data), f = m.u8(), n = table('maxp').data.readUInt16BE(4), long = table('hhea').data.readUInt16BE(34);
  const widths = Array.from({length: long}, () => m.u16());
  const lsb = Array.from({length: long}, (_, i) => f & 1 ? xMins[i] : m.i16());
  const rest = Array.from({length: n - long}, (_, i) => f & 2 ? xMins[long + i] : m.i16());
  t.data = Buffer.concat([...widths.flatMap((w, i) => [u16(w), i16(lsb[i])]), ...rest.map(i16)]);
}

if (table('glyf')?.transformed) rebuildGlyf();
if (table('hmtx').transformed) rebuildHmtx();

tables.sort((a, b) => a.tag < b.tag ? -1 : 1);
const head = Buffer.alloc(12 + 16 * count), log = Math.floor(Math.log2(count)), body = [];
head.writeUInt32BE(flavor, 0); head.writeUInt16BE(count, 4);
head.writeUInt16BE(16 << log, 6); head.writeUInt16BE(log, 8); head.writeUInt16BE((count - (1 << log)) * 16, 10);
let offset = head.length;
tables.forEach((t, i) => {
  const p = Buffer.concat([t.data, Buffer.alloc(-t.data.length & 3)]); let sum = 0;
  for (let j = 0; j < p.length; j += 4) sum = (sum + p.readUInt32BE(j)) >>> 0;
  head.write(t.tag, 12 + i * 16, 'latin1'); head.writeUInt32BE(sum, 16 + i * 16);
  head.writeUInt32BE(offset, 20 + i * 16); head.writeUInt32BE(t.data.length, 24 + i * 16);
  body.push(p); offset += p.length;
});
writeFileSync(process.argv[3], Buffer.concat([head, ...body]));
console.log(tables.map(t => t.tag.trim() + ' ' + t.data.length).join(', '));
