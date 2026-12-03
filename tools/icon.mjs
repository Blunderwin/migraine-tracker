// Draws the wombat app icon as PNGs with no dependencies.
// Run from the repo root: node tools/icon.mjs
// Writes icon-180.png (iPhone home screen), icon-192.png and icon-512.png.
import { deflateSync } from "node:zlib";
import { writeFileSync } from "node:fs";

const hex = h => [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16));
const BG = hex("#3b2466");
const e = (cx, cy, rx, ry, c, a = 1) => ({ t:"e", cx, cy, rx, ry, c:hex(c), a });

// Painted in order on a 100 x 100 square. In-app wombats are photos; the icon stays drawn.
const SHAPES = [
  e(50, 98, 40, 16, "#6e5240"),
  e(24, 30, 11, 11, "#6e5240"), e(76, 30, 11, 11, "#6e5240"),
  e(24, 31, 6, 6, "#4d382b"), e(76, 31, 6, 6, "#4d382b"),
  e(50, 55, 35, 31, "#8a6a50"),
  e(50, 68, 21, 16, "#a8896b"),
  e(29, 64, 5, 5, "#e79bb0", .45), e(71, 64, 5, 5, "#e79bb0", .45),
  e(50, 61, 13, 9, "#2b211c"),
  e(45.5, 58.5, 3, 1.6, "#5a4a42"),
  e(36, 47, 4, 4, "#1d1512"), e(64, 47, 4, 4, "#1d1512"),
  e(37.4, 45.6, 1.3, 1.3, "#ffffff"), e(65.4, 45.6, 1.3, 1.3, "#ffffff"),
  { t:"arc", cx:50, cy:63, r:10, w:2.4, half:6, c:hex("#4d382b"), a:1 }
];

function inside(s, x, y){
  if(s.t === "e"){ const dx = (x - s.cx) / s.rx, dy = (y - s.cy) / s.ry; return dx * dx + dy * dy <= 1; }
  const d = Math.hypot(x - s.cx, y - s.cy);
  return d >= s.r - s.w / 2 && d <= s.r + s.w / 2 && y >= s.cy && Math.abs(x - s.cx) <= s.half;
}

// 4 x 4 samples per pixel for smooth edges.
function draw(size){
  const S = 4, k = 100 / size, rgb = Buffer.alloc(size * size * 3);
  for(let py = 0; py < size; py++) for(let px = 0; px < size; px++){
    let r = 0, g = 0, b = 0;
    for(let sy = 0; sy < S; sy++) for(let sx = 0; sx < S; sx++){
      const x = (px + (sx + .5) / S) * k, y = (py + (sy + .5) / S) * k;
      let c = BG;
      for(const s of SHAPES) if(inside(s, x, y)) c = c.map((v, i) => v + (s.c[i] - v) * s.a);
      r += c[0]; g += c[1]; b += c[2];
    }
    const i = (py * size + px) * 3, n = S * S;
    rgb[i] = Math.round(r / n); rgb[i + 1] = Math.round(g / n); rgb[i + 2] = Math.round(b / n);
  }
  return rgb;
}

const CRC = Uint32Array.from({ length:256 }, (_, n) => { let c = n; for(let j = 0; j < 8; j++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; return c >>> 0; });
function crc32(buf){ let c = 0xffffffff; for(const b of buf) c = CRC[(c ^ b) & 255] ^ (c >>> 8); return (c ^ 0xffffffff) >>> 0; }
function chunk(type, data){
  const len = Buffer.alloc(4), crc = Buffer.alloc(4), td = Buffer.concat([Buffer.from(type, "ascii"), data]);
  len.writeUInt32BE(data.length); crc.writeUInt32BE(crc32(td));
  return Buffer.concat([len, td, crc]);
}
function png(w, h, rgb){
  const row = w * 3 + 1, raw = Buffer.alloc(row * h);
  for(let y = 0; y < h; y++){ raw[y * row] = 0; rgb.copy(raw, y * row + 1, y * w * 3, (y + 1) * w * 3); }
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(w, 0); ihdr.writeUInt32BE(h, 4); ihdr[8] = 8; ihdr[9] = 2;
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk("IHDR", ihdr), chunk("IDAT", deflateSync(raw)), chunk("IEND", Buffer.alloc(0))]);
}

for(const size of [180, 192, 512]){
  writeFileSync(new URL(`../icon-${size}.png`, import.meta.url), png(size, size, draw(size)));
  console.log(`icon-${size}.png`);
}
