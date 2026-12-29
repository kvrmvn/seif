// Из фотографии документа делает ровную карту: ищет края и выпрямляет перспективу.
// Считается на телефоне, снимок никуда не отправляется.
export async function toCanvas(src, max = 2600) {
  let im = src;
  if (src instanceof Blob) {
    try { im = await createImageBitmap(src, { imageOrientation: 'from-image' }); }
    catch { const u = URL.createObjectURL(src); im = new Image(); im.src = u; try { await im.decode(); } finally { URL.revokeObjectURL(u); } }
  }
  const w = im.videoWidth || im.naturalWidth || im.width, h = im.videoHeight || im.naturalHeight || im.height, k = Math.min(1, max / Math.max(w, h));
  const c = document.createElement('canvas'); c.width = Math.round(w * k); c.height = Math.round(h * k); c.getContext('2d', { willReadFrequently: true }).drawImage(im, 0, 0, c.width, c.height); im.close?.(); return c;
}
export const turn = c => { const o = document.createElement('canvas'); o.width = c.height; o.height = c.width; const x = o.getContext('2d', { willReadFrequently: true }); x.translate(o.width, 0); x.rotate(Math.PI / 2); x.drawImage(c, 0, 0); return o; };

/* Четыре края: градиент, преобразование Хафа, затем лучший четырёхугольник.
   Возвращает углы в долях кадра [ЛВ, ПВ, ПН, ЛН] или null. */
export function detect(canvas, ratio = 0, fine = false) {
  const k = 300 / Math.max(canvas.width, canvas.height), w = Math.max(8, Math.round(canvas.width * k)), h = Math.max(8, Math.round(canvas.height * k));
  const c = document.createElement('canvas'); c.width = w; c.height = h; const x = c.getContext('2d', { willReadFrequently: true }); x.imageSmoothingQuality = 'high'; x.filter = 'blur(1px)'; x.drawImage(canvas, 0, 0, w, h);
  const px = x.getImageData(0, 0, w, h).data, mag = new Float32Array(w * h), dir = new Float32Array(w * h);
  for (let j = 1; j < h - 1; j++) for (let i = 1; i < w - 1; i++) {
    let best = 0, bx = 0, by = 0; const o = (j * w + i) * 4, r = w * 4;
    for (let q = 0; q < 3; q++) {
      const a = px[o - r - 4 + q], b = px[o - r + q], d = px[o - r + 4 + q], e = px[o - 4 + q], f = px[o + 4 + q], g = px[o + r - 4 + q], m = px[o + r + q], n = px[o + r + 4 + q];
      const gx = d + 2 * f + n - a - 2 * e - g, gy = g + 2 * m + n - a - 2 * b - d, s = gx * gx + gy * gy; if (s > best) { best = s; bx = gx; by = gy; }
    }
    mag[j * w + i] = Math.sqrt(best); dir[j * w + i] = Math.atan2(by, bx);
  }
  const sorted = Float32Array.from(mag).sort(), strong = Math.max(28, sorted[Math.floor(sorted.length * .88)]);
  const T = 90, R = Math.ceil(Math.hypot(w, h)), acc = new Float32Array(T * (2 * R + 1)), cos = [], sin = [];
  for (let t = 0; t < T; t++) { cos.push(Math.cos(t * Math.PI / T)); sin.push(Math.sin(t * Math.PI / T)); }
  for (let j = 1; j < h - 1; j++) for (let i = 1; i < w - 1; i++) {
    const m = mag[j * w + i]; if (m < strong) continue; const t0 = Math.round(((dir[j * w + i] + Math.PI * 2) % Math.PI) / Math.PI * T), v = Math.min(m, strong * 1.3); /* длинный бледный край важнее короткого контрастного */
    for (let d = -2; d <= 2; d++) { const t = (t0 + d + T) % T, rho = Math.round(i * cos[t] + j * sin[t]); acc[t * (2 * R + 1) + rho + R] += v; }
  }
  const lines = [];
  for (let n = 0; n < 34; n++) {
    let bi = -1, bv = 0; for (let q = 0; q < acc.length; q++) if (acc[q] > bv) { bv = acc[q]; bi = q; }
    if (bi < 0 || (lines.length && bv < lines[0].v * .12)) break;
    const t = Math.floor(bi / (2 * R + 1)), rho = bi % (2 * R + 1) - R; lines.push({ t, rho, v: bv });
    for (let d = -4; d <= 4; d++) { const tt = t + d, fl = tt < 0 || tt >= T, t2 = (tt + T) % T, r2 = fl ? -rho : rho; for (let e = -5; e <= 5; e++) { const q = r2 + e + R; if (q >= 0 && q <= 2 * R) acc[t2 * (2 * R + 1) + q] = 0; } }
  }
  // уточняем каждую линию по точкам, которые на ней лежат: сетка Хафа для этого грубовата
  const pts0 = []; for (let j = 1; j < h - 1; j++) for (let i = 1; i < w - 1; i++) if (mag[j * w + i] >= strong * .6) pts0.push([i, j, (dir[j * w + i] + Math.PI * 2) % Math.PI, Math.min(mag[j * w + i], 160)]);
  for (const l of lines) { l.c = cos[l.t]; l.s = sin[l.t];
    for (const near of [3.2, 1.8]) { const an = Math.atan2(l.s, l.c); let n = 0, X = 0, Y = 0, xx = 0, yy = 0, xy = 0; for (const [i, j, d, m] of pts0) { if (Math.abs(i * l.c + j * l.s - l.rho) > near) continue; let a = Math.abs(d - an) % Math.PI; a = Math.min(a, Math.PI - a); if (a > .3) continue; n += m; X += m * i; Y += m * j; xx += m * i * i; yy += m * j * j; xy += m * i * j; }
      if (!n) break; X /= n; Y /= n; const a = .5 * Math.atan2(2 * (xy / n - X * Y), xx / n - X * X - yy / n + Y * Y); let nx = -Math.sin(a), ny = Math.cos(a); if (nx * l.c + ny * l.s < 0) { nx = -nx; ny = -ny; } if (nx * l.c + ny * l.s < .985) break; l.c = nx; l.s = ny; l.rho = X * nx + Y * ny; }
    l.t = ((Math.atan2(l.s, l.c) / Math.PI * T) % T + T) % T; }
  const adiff = (a, b) => { const d = Math.abs(a.t - b.t); return Math.min(d, T - d) * 180 / T; };
  const cross = (a, b) => { const det = a.c * b.s - a.s * b.c; return Math.abs(det) < .2 ? null : [(a.rho * b.s - b.rho * a.s) / det, (a.c * b.rho - b.c * a.rho) / det]; };
  const support = (p, q, l) => { let hit = 0; const N = 48; for (let s = 0; s < N; s++) { const u = .07 + .86 * s / (N - 1), X = p[0] + (q[0] - p[0]) * u, Y = p[1] + (q[1] - p[1]) * u; let ok = 0; for (let e = -2; e <= 2 && !ok; e++) { const i = Math.round(X + e * l.c), j = Math.round(Y + e * l.s); if (i > 0 && j > 0 && i < w - 1 && j < h - 1) { const m = mag[j * w + i]; if (m > strong * .6) { let a = Math.abs(((dir[j * w + i] + Math.PI * 2) % Math.PI) - l.t * Math.PI / T); a = Math.min(a, Math.PI - a); if (a < .35) ok = 1; } } } hit += ok; } return hit / N; };
  const pairs = []; for (let a = 0; a < lines.length; a++) for (let b = a + 1; b < lines.length; b++) if (adiff(lines[a], lines[b]) < 24) pairs.push([lines[a], lines[b]]);
  let best = null, top = 0; const pad = .04 * Math.max(w, h);
  for (let a = 0; a < pairs.length; a++) for (let b = a + 1; b < pairs.length; b++) {
    const [p, q] = pairs[a], [r, s] = pairs[b]; if (adiff(p, r) < 55 || adiff(q, s) < 55) continue;
    const pts = [cross(p, r), cross(p, s), cross(q, s), cross(q, r)]; if (pts.some(z => !z || z[0] < -pad || z[1] < -pad || z[0] > w + pad || z[1] > h + pad)) continue;
    const area = Math.abs(pts.reduce((v, z, i) => { const n = pts[(i + 1) % 4]; return v + z[0] * n[1] - n[0] * z[1]; }, 0)) / 2 / (w * h); if (area < .1 || area > .985) continue;
    const len = pts.map((z, i) => Math.hypot(z[0] - pts[(i + 1) % 4][0], z[1] - pts[(i + 1) % 4][1])); if (Math.min(...len) < 24) continue;
    const sides = [support(pts[0], pts[1], p), support(pts[1], pts[2], s), support(pts[2], pts[3], q), support(pts[3], pts[0], r)], mean = (sides[0] + sides[1] + sides[2] + sides[3]) / 4; if (Math.min(...sides) < .42 || mean < .62) continue;
    let ar = (len[0] + len[2]) / (len[1] + len[3]); if (ar < 1) ar = 1 / ar;
    const score = Math.min(mean, .8) + .9 * Math.sqrt(area) + (ratio ? -.9 * Math.min(1, Math.max(0, Math.abs(Math.log(ar / ratio)) - .2)) /* наклон камеры меняет пропорцию на 10-20% */ : 0); if (score > top) { top = score; best = pts; }
  }
  if (!best) return null; const q = order(best.map(z => [z[0] / w, z[1] / h]), w / h);
  return (fine ? refine(canvas, refine(canvas, q, .013), .006) : q).map(z => z.map(v => Math.min(1, Math.max(0, v))));
}
/* Второй проход по крупному снимку: вдоль каждой стороны ищем настоящий перепад и заново проводим прямую */
function refine(canvas, quad, reach) {
  const k = Math.min(1, 1100 / Math.max(canvas.width, canvas.height)), w = Math.round(canvas.width * k), h = Math.round(canvas.height * k), c = document.createElement('canvas'); c.width = w; c.height = h;
  const x = c.getContext('2d', { willReadFrequently: true }); x.drawImage(canvas, 0, 0, w, h); const px = x.getImageData(0, 0, w, h).data, q = quad.map(z => [z[0] * w, z[1] * h]), R = Math.round(reach * Math.max(w, h)), N = 80;
  const at = (X, Y) => { const i = Math.round(X), j = Math.round(Y); return i < 0 || j < 0 || i >= w || j >= h ? -1 : (j * w + i) * 4; };
  const sides = q.map((a, n) => {
    const b = q[(n + 1) % 4], L = Math.hypot(b[0] - a[0], b[1] - a[1]), t = [(b[0] - a[0]) / L, (b[1] - a[1]) / L], o = [t[1], -t[0]], pts = []; // o смотрит наружу
    for (let s = 0; s < N; s++) { const u = (.09 + .82 * s / (N - 1)) * L, row = []; let top = 0;
      for (let e = -R; e <= R; e++) { let v = 0; for (let d = 1; d <= 3; d++) { const X = a[0] + t[0] * u, Y = a[1] + t[1] * u, i = at(X + o[0] * (e + d), Y + o[1] * (e + d)), j = at(X + o[0] * (e - d), Y + o[1] * (e - d)); if (i < 0 || j < 0) { v = 0; break; } v += Math.max(Math.abs(px[i] - px[j]), Math.abs(px[i + 1] - px[j + 1]), Math.abs(px[i + 2] - px[j + 2])); } row.push(v); top = Math.max(top, v); }
      if (top > 30) row.forEach((v, i) => { if (v > top * .55 && v >= (row[i - 1] ?? 0) && v > (row[i + 1] ?? 0)) pts.push([u, i - R, v / top]); }); }
    let best = null, most = 0; for (let i = 0; i < pts.length; i++) for (let j = i + 1; j < pts.length; j += 3) { const du = pts[j][0] - pts[i][0]; if (du < L * .3) continue; const m = (pts[j][1] - pts[i][1]) / du; if (Math.abs(m) > .12) continue; const z = pts[i][1] - m * pts[i][0]; let n2 = 0; for (const p of pts) if (Math.abs(p[1] - m * p[0] - z) < 1.6) n2 += p[2]; n2 += .004 * N * z / R; if (n2 > most) { most = n2; best = [m, z]; } }
    let m = 0, z = 0; if (best && most > N * .4) { const inl = pts.filter(p => Math.abs(p[1] - best[0] * p[0] - best[1]) < 1.6), k = inl.length, mu = inl.reduce((s, p) => s + p[0], 0) / k, me = inl.reduce((s, p) => s + p[1], 0) / k; m = inl.reduce((s, p) => s + (p[0] - mu) * (p[1] - me), 0) / inl.reduce((s, p) => s + (p[0] - mu) ** 2, 0); z = me - m * mu; }
    return [[a[0] + o[0] * z, a[1] + o[1] * z], [t[0] + o[0] * m, t[1] + o[1] * m]];
  });
  return sides.map((s, n) => { const p = sides[(n + 3) % 4], det = p[1][0] * s[1][1] - p[1][1] * s[1][0]; if (Math.abs(det) < .2) return quad[n]; const v = ((s[0][0] - p[0][0]) * s[1][1] - (s[0][1] - p[0][1]) * s[1][0]) / det; return [(p[0][0] + p[1][0] * v) / w, (p[0][1] + p[1][1] * v) / h]; });
}
export function order(p, k = 1) { // по часовой стрелке, начиная с левого верхнего
  const cx = p.reduce((s, z) => s + z[0], 0) / 4, cy = p.reduce((s, z) => s + z[1], 0) / 4;
  const q = [...p].sort((a, b) => Math.atan2(a[1] - cy, (a[0] - cx) * k) - Math.atan2(b[1] - cy, (b[0] - cx) * k));
  let i = 0, m = 9; q.forEach((z, n) => { const s = z[0] * k + z[1]; if (s < m) { m = s; i = n; } }); return [...q.slice(i), ...q.slice(0, i)];
}
function homography(from, to) {
  const A = []; for (let i = 0; i < 4; i++) { const [x, y] = from[i], [u, v] = to[i]; A.push([x, y, 1, 0, 0, 0, -u * x, -u * y, u], [0, 0, 0, x, y, 1, -v * x, -v * y, v]); }
  for (let i = 0; i < 8; i++) { let p = i; for (let r = i + 1; r < 8; r++) if (Math.abs(A[r][i]) > Math.abs(A[p][i])) p = r; [A[i], A[p]] = [A[p], A[i]]; for (let r = 0; r < 8; r++) if (r !== i) { const f = A[r][i] / A[i][i]; for (let q = i; q < 9; q++) A[r][q] -= f * A[i][q]; } }
  return A.map((r, i) => r[8] / r[i]);
}
/* quad в долях кадра; ratio: пропорция документа по длинной стороне, 0: как на снимке */
export function flatten(src, quad, ratio, max = 1600) {
  const q = quad.map(z => [z[0] * src.width, z[1] * src.height]), d = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1]);
  const sw = (d(q[0], q[1]) + d(q[3], q[2])) / 2, sh = (d(q[0], q[3]) + d(q[1], q[2])) / 2; let ar = sw / sh; if (ratio) ar = ar >= 1 ? ratio : 1 / ratio;
  const long = Math.round(Math.min(max, Math.max(sw, sh, 600))), W = ar >= 1 ? long : Math.round(long * ar), H = ar >= 1 ? Math.round(long / ar) : long;
  const [a, b, c, e, f, g, m, n] = homography([[0, 0], [W, 0], [W, H], [0, H]], q), s = src.getContext('2d', { willReadFrequently: true }).getImageData(0, 0, src.width, src.height).data, w = src.width, h = src.height;
  const out = document.createElement('canvas'); out.width = W; out.height = H; const x = out.getContext('2d'), im = x.createImageData(W, H), o = im.data;
  for (let j = 0, t = 0; j < H; j++) for (let i = 0; i < W; i++, t += 4) {
    const z = m * i + n * j + 1, X = Math.min(w - 1.001, Math.max(0, (a * i + b * j + c) / z)), Y = Math.min(h - 1.001, Math.max(0, (e * i + f * j + g) / z)), i0 = X | 0, j0 = Y | 0, u = X - i0, v = Y - j0, p = (j0 * w + i0) * 4, r = w * 4;
    for (let k = 0; k < 3; k++) o[t + k] = (s[p + k] * (1 - u) + s[p + 4 + k] * u) * (1 - v) + (s[p + r + k] * (1 - u) + s[p + r + 4 + k] * u) * v; o[t + 3] = 255;
  }
  x.putImageData(im, 0, 0); return out;
}
export const jpeg = c => new Promise((ok, no) => c.toBlob(b => b ? ok(b) : no(new Error('jpeg')), 'image/jpeg', .87));
