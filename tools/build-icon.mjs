// iOS 用アイコン（1024px PNG）を作る。形は Android の ic_fg.xml と同じ（心電図の入ったキー）
import fs from 'node:fs';
import zlib from 'node:zlib';
const N = 1024, k = N / 80, ox = 14, oy = 14;                    // 108 の図から中央 80 を切り出す
const pts = [[34, 56], [43, 56], [48, 43], [56, 67], [62, 52], [65, 56], [74, 56]];
const seg = (x, y, [ax, ay], [bx, by]) => { const t = Math.max(0, Math.min(1, ((x - ax) * (bx - ax) + (y - ay) * (by - ay)) / ((bx - ax) ** 2 + (by - ay) ** 2))); return Math.hypot(x - ax - t * (bx - ax), y - ay - t * (by - ay)); };
const cov = d => Math.max(0, Math.min(1, 0.5 - d * k));          // 縁のなめらかさ
const raw = Buffer.alloc(N * (N * 3 + 1));
for (let j = 0; j < N; j++) for (let i = 0; i < N; i++) {
  const x = ox + (i + 0.5) / k, y = oy + (j + 0.5) / k;
  const qx = Math.abs(x - 54) - 26 + 8, qy = Math.abs(y - 54) - 24 + 8;
  const box = cov(Math.hypot(Math.max(qx, 0), Math.max(qy, 0)) + Math.min(Math.max(qx, qy), 0) - 8);
  const line = cov(Math.min(...pts.slice(1).map((p, n) => seg(x, y, pts[n], p))) - 2);
  const w = box * (1 - line);
  [15, 124, 138].forEach((c, n) => { raw[j * (N * 3 + 1) + 1 + i * 3 + n] = Math.round(c + (255 - c) * w); });
}
const chunk = (t, d) => { const b = Buffer.concat([Buffer.from(t), d]), o = Buffer.alloc(b.length + 8); o.writeUInt32BE(d.length); b.copy(o, 4); o.writeUInt32BE(zlib.crc32(b), b.length + 4); return o; };
const head = Buffer.alloc(13); head.writeUInt32BE(N, 0); head.writeUInt32BE(N, 4); head[8] = 8; head[9] = 2;
const dir = new URL('../ios/App/Assets.xcassets/', import.meta.url);
fs.writeFileSync(new URL('AppIcon.appiconset/icon.png', dir), Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', head), chunk('IDAT', zlib.deflateSync(raw, { level: 9 })), chunk('IEND', Buffer.alloc(0))]));
fs.writeFileSync(new URL('AppIcon.appiconset/Contents.json', dir), JSON.stringify({ images: [{ filename: 'icon.png', idiom: 'universal', platform: 'ios', size: '1024x1024' }], info: { author: 'xcode', version: 1 } }, null, 2) + '\n');
fs.writeFileSync(new URL('Contents.json', dir), '{ "info": { "author": "xcode", "version": 1 } }\n');
