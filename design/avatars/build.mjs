// Cuts the characters out of the magenta sheets: bun design/avatars/build.mjs
// Result: game/avatars/set/<character>.png, 512x512, transparent. The game puts them on the player's color.
import {rmSync, mkdirSync, writeFileSync} from 'fs';
import {CHARACTERS} from './characters.mjs';
const here = import.meta.dir + '/', out = here + '../../game/avatars/set/', C = 512, N = C * C;
const run = (args, stdin) => { const r = Bun.spawnSync(['ffmpeg', '-nostdin', '-v', 'error', '-y', ...args], {stdin}); if (r.exitCode) throw Error(r.stderr.toString()); return r.stdout; };
rmSync(out, {recursive: true, force: true}); mkdirSync(out, {recursive: true});
const tiles = [];
CHARACTERS.forEach(([id], n) => {
  // 4:4:4 decoding keeps the soft color edges of the JPEG in place
  const px = run(['-i', here + `sheets/${Math.floor(n / 4) + 1}.jpg`, '-vf', `scale=in_range=pc:flags=accurate_rnd+full_chroma_int,crop=${C}:${C}:${n % 2 * C}:${Math.floor(n % 4 / 2) * C}`, '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-']);
  const key = new Float32Array(N), dist = new Uint8Array(N).fill(99), out4 = new Uint8Array(N * 4);
  for (let i = 0; i < N; i++) { const r = px[i * 3], g = px[i * 3 + 1], b = px[i * 3 + 2]; key[i] = Math.min(r, b) - g; if (key[i] > 190) dist[i] = 0; }
  // distance to the background, up to 8 pixels
  for (let d = 1; d <= 8; d++) for (let i = 0; i < N; i++) if (dist[i] == 99) { const x = i % C; if ((x && dist[i - 1] == d - 1) || (x < C - 1 && dist[i + 1] == d - 1) || dist[i - C] == d - 1 || dist[i + C] == d - 1) dist[i] = d; }
  for (let i = 0; i < N; i++) {
    let [r, g, b] = px.subarray(i * 3, i * 3 + 3), a = 1;
    if (dist[i] <= 6) {
      a = dist[i] ? 1 - Math.min(1, Math.max(0, (key[i] - 14) / 200)) : 0;
      if (a > .04) { r = (r - (1 - a) * 255) / a; g = g / a; b = (b - (1 - a) * 255) / a;
        // what is left of the magenta: red and blue together above green
        const spill = Math.min(r, b) - g; if (spill > 0) { r -= spill; b -= spill; } }
      else a = 0;
    }
    out4.set([r, g, b].map(v => Math.max(0, Math.min(255, Math.round(v)))), i * 4); out4[i * 4 + 3] = Math.round(a * 255);
  }
  // square crop: from just above the head to the lower edge, centered on the head
  let top = 0, sum = 0, cnt = 0; const solid = (x, y) => out4[(y * C + x) * 4 + 3] > 128;
  find: for (; top < C; top++) { let k = 0; for (let x = 0; x < C; x++) if (solid(x, top) && ++k > 3) break find; }
  for (let y = top; y < top + (C - top) * .6; y++) for (let x = 0; x < C; x++) if (solid(x, y)) { sum += x; cnt++; }
  const z = Math.min(C - 4, C - top + 14), x = Math.round(Math.max(2, Math.min(C - 2 - z, sum / cnt - z / 2)));
  run(['-f', 'rawvideo', '-pix_fmt', 'rgba', '-s', `${C}x${C}`, '-i', '-', '-vf', `crop=${z}:${z - 2}:${x}:${C - z},scale=${C}:${C}:flags=lanczos`, '-frames:v', '1', out + id + '.png'], out4);
  tiles.push(id);
});
// one sheet for the mockup, 6 per row
const inputs = tiles.flatMap(id => ['-i', out + id + '.png']);
const layout = tiles.map((_, i) => `${i % 6 * 256}_${Math.floor(i / 6) * 256}`).join('|');
mkdirSync(here + '../mockups/assets', {recursive: true});
run([...inputs, '-filter_complex', tiles.map((_, i) => `[${i}]scale=256:256:flags=lanczos,format=rgba[t${i}]`).join(';') + ';' + tiles.map((_, i) => `[t${i}]`).join('') + `xstack=inputs=24:layout=${layout}:fill=0x00000000`, '-frames:v', '1', '-quality', '88', here + '../mockups/assets/avatars.webp']);
console.log(tiles.length, 'characters');
