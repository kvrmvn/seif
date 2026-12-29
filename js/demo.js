// Образцы для пробной версии: нарисованы, на настоящие бланки не похожи
import { jpeg } from './scan.js';
const draw = (o, back) => { const c = document.createElement('canvas'); c.width = 1200; c.height = Math.round(1200 / o.ratio); const x = c.getContext('2d'), H = c.height; x.fillStyle = o.bg; x.fillRect(0, 0, 1200, H);
  for (let k = 0; k < 46; k++) { x.beginPath(); x.strokeStyle = k % 2 ? o.l1 : o.l2; x.lineWidth = 1.6; for (let i = 0; i <= 1200; i += 10) x.lineTo(i, H / 2 + (k - 23) * 26 + 70 * Math.sin(i / 130 + k / (back ? 5 : 3)) * Math.cos(i / 320 + k / 9)); x.stroke(); }
  x.fillStyle = o.ink; const t = (s, X, Y, size, w = 500) => { x.font = `${w} ${size}px Onest, system-ui, sans-serif`; x.fillText(s, X, Y); };
  if (!back) { t(o.head, 60, 104, 50, 700); x.fillStyle = o.ph; x.beginPath(); x.roundRect(60, 160, 300, 390, 22); x.fill(); x.fillStyle = o.bg; x.beginPath(); x.arc(210, 312, 74, 0, 7); x.fill(); x.beginPath(); x.ellipse(210, 520, 126, 118, 0, Math.PI, 0); x.fill(); x.fillStyle = o.ink; o.rows.forEach(([k, v], i) => { t(k, 420, 196 + i * 118, 27); t(v, 420, 244 + i * 118, 42, 650); }); }
  else { t('Обратная сторона', 60, 104, 50, 700); o.back.forEach((s, i) => t(s, 60, 200 + i * 74, 38)); x.font = '500 44px Martian, monospace'; ['ОБРАЗЕЦ<<НЕ<ДОКУМЕНТ<<<<<<', '0000000<<0<<000000<<<<<<<<'].forEach((s, i) => x.fillText(s, 60, H - 130 + i * 66)); }
  x.save(); x.translate(1200 - 330, H - 60); x.rotate(-.12); x.globalAlpha = .8; t('ОБРАЗЕЦ', 0, 0, 62, 800); x.restore(); return c; };
export async function samples() {
  try { await Promise.all([document.fonts.load('700 50px Onest', 'Ая'), document.fonts.load('500 44px Martian', 'А<')]); } catch { }
  const plus = d => { const n = new Date(); n.setDate(n.getDate() + d); return `${n.getFullYear()}-${String(n.getMonth() + 1).padStart(2, '0')}-${String(n.getDate()).padStart(2, '0')}`; }, C = 1.586;
  const list = [
    { type: 'id', f: { person: 'Анна Примерова', number: 'ОБ0000000', pin: '0000000А000ОБ0', until: plus(2900) }, o: { ratio: C, head: 'Карта для пробы', bg: '#fff3f5', l1: '#f3b4c4', l2: '#b9c8f4', ink: '#33204a', ph: '#e59bb0', rows: [['Фамилия', 'Примерова'], ['Имя', 'Анна'], ['Номер', 'ОБ0000000']], back: ['Личный номер: 0000000А000ОБ0', 'Адрес: город Примерный, дом 1'] } },
    { type: 'licence', f: { person: 'Анна Примерова', number: '0АА 000000', cats: 'B, B1', until: plus(43) }, o: { ratio: C, head: 'Права для пробы', bg: '#fff6e6', l1: '#f6cb8c', l2: '#f3b7b0', ink: '#4a2607', ph: '#eaa85a', rows: [['Имя', 'Анна Примерова'], ['Номер', '0АА 000000'], ['Категории', 'B, B1']], back: ['B1: с 01.01.2020', 'B: с 01.01.2020'] } },
    { type: 'residence', f: { person: 'Анна Примерова', number: 'ВЖ0000000', until: plus(700) }, o: { ratio: C, head: 'Вид на жительство, проба', bg: '#eef4ff', l1: '#a9c4f5', l2: '#f0bccb', ink: '#12265c', ph: '#86a6e6', rows: [['Имя', 'Анна Примерова'], ['Номер', 'ВЖ0000000'], ['Страна', 'Примерия']], back: ['Основание: образец', 'Адрес: город Примерный, дом 1'] } },
  ];
  return Promise.all(list.map(async ({ type, f, o }, i) => { const s = {}; for (const b of [0, 1]) { const c = draw(o, b); s[b] = { blob: await jpeg(c), w: c.width, h: c.height }; } return { doc: { type, f, created: i + 1 }, sides: s }; }));
}
