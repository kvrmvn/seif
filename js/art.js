// Гильош: тонкие линии, какими защищают бланки документов
const NS = 'http://www.w3.org/2000/svg';
export function svg(tag, attrs = {}, ...kids) { const e = document.createElementNS(NS, tag); for (const k in attrs) e.setAttribute(k, attrs[k]); e.append(...kids); return e; }
const path = pts => 'M' + pts.map(p => p[0].toFixed(1) + ' ' + p[1].toFixed(1)).join('L');
export function rosette(cls = 'rosette') {
  const g = svg('g', { fill: 'none', 'stroke-width': .55 });
  [[88, 9, 12], [66, 13, 9], [43, 17, 7], [23, 9, 5]].forEach(([r, a, n], ring) => { for (let k = 0; k < 9; k++) { const pts = []; for (let i = 0; i <= 260; i++) { const t = i / 260 * Math.PI * 2, q = r + a * Math.sin(n * t + k * Math.PI * 2 / 9); pts.push([100 + q * Math.cos(t), 100 + q * Math.sin(t)]); } g.append(svg('path', { d: path(pts), class: 'l' + ring % 2 })); } });
  return svg('svg', { viewBox: '0 0 200 200', class: cls, 'aria-hidden': 'true' }, g);
}
export function weave(cls = 'weave', seed = 3) {
  const g = svg('g', { fill: 'none', 'stroke-width': .7 });
  for (let k = 0; k < 26; k++) { const pts = []; for (let x = -4; x <= 324; x += 4) pts.push([x, 100 + (k - 13) * 9 + 26 * Math.sin(x / 38 + k / seed) * Math.cos(x / 90 + k / 11)]); g.append(svg('path', { d: path(pts), class: 'l' + k % 2 })); }
  return svg('svg', { viewBox: '0 0 320 200', preserveAspectRatio: 'xMidYMid slice', class: cls, 'aria-hidden': 'true' }, g);
}
