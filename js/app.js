import * as C from './crypto.js';
import { makeDb } from './db.js';
import * as Scan from './scan.js';
import { rosette, weave, svg } from './art.js';

const DEMO = !!document.querySelector('meta[name=demo]'), db = makeDb(DEMO);
const app = document.getElementById('app'), over = document.getElementById('over'), veil = document.getElementById('veil'), toastEl = document.getElementById('toast');
const IOS = /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
const INSTALLED = navigator.standalone === true || matchMedia('(display-mode: standalone)').matches;
const CARD = 1.586, PASS = 1.42;

/* Виды документов: поля необязательны, пустые на экране не показываются */
const TYPES = {
  id: { name: 'ID-карта', sides: ['Лицевая сторона', 'Обратная сторона'], ratio: CARD, c: '#ffb0c4', t: '#3a0716', f: ['person', 'number', 'pin', 'until'] },
  licence: { name: 'Водительские права', sides: ['Лицевая сторона', 'Обратная сторона'], ratio: CARD, c: '#ffd39a', t: '#3b1d00', f: ['person', 'number', 'cats', 'until'] },
  residence: { name: 'Вид на жительство', sides: ['Лицевая сторона', 'Обратная сторона'], ratio: CARD, c: '#bcd3ff', t: '#0b1c52', f: ['person', 'number', 'pin', 'until'] },
  passport: { name: 'Паспорт', sides: ['Страница с фото', 'Другая страница'], ratio: PASS, c: '#141f7c', t: '#ffffff', f: ['person', 'number', 'pin', 'issued', 'until'] },
  car: { name: 'Техпаспорт', sides: ['Лицевая сторона', 'Обратная сторона'], ratio: CARD, c: '#ff8a66', t: '#3a0c00', f: ['plate', 'vin', 'number'] },
  insurance: { name: 'Страховка', sides: ['Первая страница', 'Вторая страница'], ratio: 0, c: '#ffffff', t: '#0f1230', f: ['company', 'number', 'phone', 'until'] },
  other: { name: 'Другой документ', sides: ['Первая сторона', 'Вторая сторона'], ratio: 0, c: '#d9dcee', t: '#0f1230', f: ['person', 'number', 'until'] },
};
const FIELDS = { person: 'Имя и фамилия', number: 'Номер', pin: 'Личный номер', cats: 'Категории', issued: 'Дата выдачи', until: 'Действует до', plate: 'Госномер', vin: 'VIN', company: 'Компания', phone: 'Телефон' };
const WIDE = new Set(['person', 'company']), DATES = new Set(['until', 'issued']);
const FORMATS = [[CARD, 'Карта'], [PASS, 'Паспорт'], [0, 'Лист']];

/* ---------- мелочи ---------- */
const h = (tag, props = {}, ...kids) => {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(props || {})) { if (v == null || v === false) continue; if (k === 'oncancel') e.addEventListener('cancel', x => x.target === e && v()); /* cancel всплывает и от выбора файла */ else if (k.startsWith('on')) e.addEventListener(k.slice(2), v); else if (k === 'class') e.className = v; else if (k === 'vars') for (const n in v) e.style.setProperty(n, v[n]); else if (k === 'value') e.value = v; else e.setAttribute(k, v === true ? '' : v); }
  e.append(...kids.flat().filter(x => x != null && x !== false)); return e;
};
const ICON = { back: 'M15 5l-7 7 7 7', gear: 'M4 7h9M19 7h1M4 17h1M11 17h9M13 7a3 3 0 1 0 6 0a3 3 0 1 0-6 0M5 17a3 3 0 1 0 6 0a3 3 0 1 0-6 0', flip: 'M4 9a8 4 0 0 1 16 0M4 9l-1-4M4 9l4-1M20 15a8 4 0 0 1-16 0M20 15l1 4M20 15l-4 1', full: 'M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5', close: 'M6 6l12 12M18 6L6 18', edit: 'M4 20l1-5L16 4l4 4L9 19zM14 6l4 4', share: 'M12 15V3M8 7l4-4 4 4M6 11H5v10h14V11h-1' };
const icon = n => svg('svg', { viewBox: '0 0 24 24', 'aria-hidden': 'true' }, svg('path', { d: ICON[n] }));
const iconBtn = (n, label, onclick) => h('button', { class: 'icon', type: 'button', 'aria-label': label, onclick }, icon(n));
let toastT; const toast = t => { toastEl.textContent = t; toastEl.classList.add('on'); clearTimeout(toastT); toastT = setTimeout(() => toastEl.classList.remove('on'), 2200); };
const plural = (n, a, b, c) => { const m = n % 100, k = n % 10; return m > 10 && m < 20 ? c : k === 1 ? a : k > 1 && k < 5 ? b : c; };
const ruDate = s => /^\d{4}-\d\d-\d\d$/.test(s) ? s.split('-').reverse().join('.') : s;
const daysTo = s => { if (!/^\d{4}-\d\d-\d\d$/.test(s || '')) return null; const [y, m, d] = s.split('-').map(Number), n = new Date(); return Math.round((Date.UTC(y, m - 1, d) - Date.UTC(n.getFullYear(), n.getMonth(), n.getDate())) / 864e5); };
const expiry = s => { const d = daysTo(s); return d === null ? null : d < 0 ? 'срок истёк' : d === 0 ? 'последний день' : d <= 60 ? `ещё ${d} ${plural(d, 'день', 'дня', 'дней')}` : null; };
const wait = ms => new Promise(r => setTimeout(r, ms));
const title = d => d.type === 'other' && d.name ? d.name : TYPES[d.type].name;

/* ---------- состояние ---------- */
let meta = null, key = null, docs = [], urls = new Map(), stack = [], picking = 0, hiddenAt = 0, idle, onLock = new Set();
const saveMeta = () => db.write([['meta', 'vault', meta]]);

async function loadDocs() {
  docs = []; let broken = 0;
  for (const r of await db.all('docs')) try { docs.push({ ...await C.openJson(key, r, 'doc:' + r.id), id: r.id }); } catch { broken++; }
  docs = docs.filter(d => TYPES[d.type]).sort((a, b) => a.created - b.created); if (broken) toast('Часть записей повреждена. Восстановите их из копии.');
}
async function url(id) {
  if (urls.has(id)) return urls.get(id); const r = await db.get('imgs', id); if (!r || !key) return '';
  const u = URL.createObjectURL(new Blob([await C.open(key, r, 'img:' + id)], { type: 'image/jpeg' })); if (!key) { URL.revokeObjectURL(u); return ''; } urls.set(id, u); return u;
}
const dropUrl = id => { if (urls.has(id)) { URL.revokeObjectURL(urls.get(id)); urls.delete(id); } };
function lock() {
  if (DEMO || !key) return; key = null; docs = []; for (const u of urls.values()) URL.revokeObjectURL(u); urls.clear(); stack = []; for (const f of onLock) f(); onLock.clear(); over.replaceChildren(); app.replaceChildren(); gate();
}
const LOCKS = [[0, 'сразу'], [60, 'через минуту'], [300, 'через 5 минут']];
document.addEventListener('visibilitychange', () => {
  if (document.hidden) { hiddenAt = Date.now(); if (key && !DEMO) veil.hidden = false; return; }
  const away = (Date.now() - hiddenAt) / 1000; if (key && !DEMO && away > (Date.now() < picking ? 300 : meta?.lock ?? 60)) lock(); veil.hidden = true;
});
const awake = () => { clearTimeout(idle); idle = setTimeout(lock, 5 * 60e3); }; for (const t of ['pointerdown', 'keydown']) addEventListener(t, awake, true);

/* ---------- переходы ---------- */
const still = matchMedia('(prefers-reduced-motion: reduce)');
async function show(fn, morph) {
  const el = await fn(); if (!el) return; const put = () => { app.replaceChildren(el); scrollTo(0, 0); };
  if (morph && document.startViewTransition && !still.matches && !document.hidden) { try { await document.startViewTransition(put).updateCallbackDone; } catch { if (!el.isConnected) put(); } } else put();
}
async function go(fn, morph) { stack.push(fn); try { history.pushState({ n: stack.length }, ''); } catch { } await show(fn, morph); }
const back = () => { if (stack.length < 2) return; try { history.back(); } catch { pop(); } };
const pop = () => { if (!key || stack.length < 2) return; stack.pop(); show(stack.at(-1), true); };
addEventListener('popstate', () => { if (over.childElementCount) { over.lastElementChild.dispatchEvent(new Event('cancel')); try { history.pushState({}, ''); } catch { } return; } pop(); });
const top = (t, right, left) => h('div', { class: 'bar' }, left === undefined ? iconBtn('back', 'Назад', back) : left, h('h1', {}, t), right || h('span', { class: 'icon', style: 'visibility:hidden' }));
const home1 = () => { stack = []; return go(home); };

function ask({ title: t, text, yes, bad, field, no = 'Отмена', check }) { // свой диалог вместо системного
  return new Promise(res => {
    const inp = field && h('input', { type: 'password', id: 'ask-pass', autocomplete: 'current-password', 'aria-label': field, placeholder: field, required: true }), err = h('p', { class: 'err', role: 'alert', hidden: true }), ok = h('button', { class: 'btn' + (bad ? ' bad' : '') }, yes);
    const end = v => { onLock.delete(gone); box.remove(); res(v); }, gone = () => end(null);
    const box = h('div', { class: 'ask', role: 'dialog', 'aria-modal': 'true', 'aria-label': t, oncancel: gone, onclick: e => e.target === box && gone(), onkeydown: e => e.key === 'Escape' && gone() },
      h('form', { onsubmit: async e => { e.preventDefault(); if (!check) return end(inp ? inp.value : true); ok.disabled = true; try { end(await check(inp.value)); } catch (x) { err.textContent = x.say || 'Пароль не подошёл.'; err.hidden = false; inp.select(); } ok.disabled = false; } },
        h('h2', {}, t), text && h('p', { class: 'hint' }, text), inp, err, h('div', { class: 'stackb' }, ok, h('button', { type: 'button', class: 'btn line', onclick: gone }, no))));
    onLock.add(gone); over.append(box); (inp || ok).focus();
  });
}

/* ---------- вход ---------- */
async function gate() {
  veil.hidden = true; meta = await db.get('meta', 'vault'); if (meta) return show(unlockScreen); if (IOS && !INSTALLED && !sessionStorage.getItem('web')) return show(installScreen); return show(welcome);
}
const gateBox = (...k) => h('section', { class: 'gate dark' }, h('div', { class: 'art' }, rosette()), ...k);
const installScreen = () => gateBox(h('h1', {}, 'Сначала добавьте сейф на экран «Домой»'),
  h('p', { class: 't' }, 'У значка своё хранилище. Если внести документы здесь, в Safari, в приложении их не будет.'),
  h('ol', { class: 'steps' }, h('li', {}, h('span', { class: 'icon' }, icon('share')), h('span', {}, 'Нажмите «Поделиться». На новых iOS эта кнопка в меню «…»')), h('li', {}, h('span', { class: 'icon' }, svg('svg', { viewBox: '0 0 24 24' }, svg('path', { d: 'M5 4h14v16H5zM12 8v8M8 12h8' }))), h('span', {}, 'Выберите «На экран „Домой“»')), h('li', {}, h('span', { class: 'icon' }, icon('full')), h('span', {}, 'Откройте «Сейф» с нового значка'))),
  h('button', { class: 'link', onclick: () => { try { sessionStorage.setItem('web', '1'); } catch { } show(welcome); } }, 'Продолжить в браузере'));
const welcome = () => gateBox(h('h1', {}, 'Личный сейф'), h('p', { class: 't' }, 'Документы всегда в телефоне: сфотографировали, открыли, перевернули. Они зашифрованы и никуда не отправляются.'),
  h('div', { class: 'stackb' }, h('button', { class: 'btn', onclick: () => show(createScreen) }, 'Создать сейф'), h('button', { class: 'btn line', onclick: restoreNew }, 'Восстановить из копии')));

const passField = (id, label, auto) => h('label', { class: 'f', for: id }, label, h('input', { id, type: 'password', autocomplete: auto, required: true }));
const weak = p => p.length < 8 ? 'Нужно не меньше 8 знаков.' : /^(.)\1+$/.test(p) || /^(12345678|87654321|qwertyui|password|йцукенгш)/i.test(p) ? 'Такой пароль подберут первым. Возьмите другой.' : '';
async function makeVault(password) {
  const salt = C.rnd(16), master = await C.newMaster(), kek = await C.passwordKey(password, salt), pw = await C.wrap(master, kek);
  meta = { v: 1, salt, iter: C.ITER, pw, face: null, fails: 0, until: 0, lock: 60, created: Date.now(), backupAt: 0, changedAt: 0 }; await saveMeta(); try { await navigator.storage?.persist?.(); } catch { }
  key = await C.unwrap(pw, kek); return master;
}
function createScreen() {
  const err = h('p', { class: 'err', role: 'alert', hidden: true }), btn = h('button', { class: 'btn' }, 'Создать сейф');
  const box = gateBox(h('h1', {}, 'Придумайте пароль'), h('form', { class: 'form', onsubmit: async e => {
    e.preventDefault(); const [a, b] = ['p1', 'p2'].map(i => box.querySelector('#' + i).value), bad = weak(a) || (a !== b ? 'Пароли не совпали.' : ''); err.textContent = bad; err.hidden = !bad; if (bad) return;
    btn.disabled = true; box.classList.add('busy'); const master = await makeVault(a); await loadDocs(); if (await C.faceAvailable() && await ask({ title: 'Открывать по Face ID?', text: 'Пароль останется запасным способом. Вместо Face ID может быть Touch ID или код телефона.', yes: 'Включить', no: 'Не сейчас' })) await turnFaceOn(master); await home1();
  } }, passField('p1', 'Пароль, лучше фраза из трёх-четырёх слов', 'new-password'), passField('p2', 'Ещё раз', 'new-password'), err, h('p', { class: 'hint' }, 'Восстановить забытый пароль нельзя: его не знает никто, кроме вас. Запишите его и храните отдельно от телефона.'), btn));
  return box;
}
async function turnFaceOn(master) {
  try { picking = Date.now() + 120e3; meta.face = await C.enrollFace(master); await saveMeta(); toast('Готово: сейф открывается по лицу'); return true; }
  catch (e) { toast(e.message === 'no-prf' ? 'Этот браузер не умеет хранить ключ под Face ID' : 'Face ID не включён'); return false; } finally { picking = 0; }
}
async function checkPassword(password, extractable) { // общий счётчик ошибок для всех мест, где спрашиваем пароль
  const left = meta.until - Date.now(); if (left > 0) throw Object.assign(new Error('wait'), { say: `Слишком много ошибок. Подождите ${Math.ceil(left / 1000)} с.` });
  try { const k = await C.unwrap(meta.pw, await C.passwordKey(password, meta.salt, meta.iter), extractable); if (meta.fails) { meta.fails = 0; meta.until = 0; await saveMeta(); } return k; }
  catch { meta.fails++; if (meta.fails >= 5) meta.until = Date.now() + Math.min(3600, 30 * 2 ** (meta.fails - 5)) * 1000; await saveMeta(); throw Object.assign(new Error('bad'), { say: meta.fails >= 5 ? `Пароль не подошёл. Следующая попытка через ${Math.ceil((meta.until - Date.now()) / 1000)} с.` : 'Пароль не подошёл.' }); }
}
function unlockScreen() {
  const err = h('p', { class: 'err', role: 'alert', hidden: true }), btn = h('button', { class: 'btn' }, 'Открыть'), fail = t => { err.textContent = t; err.hidden = false; };
  const enter = async k => { key = k; awake(); await loadDocs(); await home1(); };
  const face = async () => { box.classList.add('busy'); err.hidden = true; try { await enter(await C.openFace(meta.face)); } catch { fail('Face ID не сработал. Введите пароль.'); } box.classList.remove('busy'); };
  const box = gateBox(h('h1', {}, 'Личный сейф'), h('form', { class: 'form', onsubmit: async e => {
    e.preventDefault(); err.hidden = true; btn.disabled = true; box.classList.add('busy'); const i = box.querySelector('#pass'); try { await enter(await checkPassword(i.value, false)); } catch (x) { fail(x.say || 'Не получилось открыть сейф.'); i.select(); } btn.disabled = false; box.classList.remove('busy');
  } }, passField('pass', 'Пароль', 'current-password'), err, btn, meta.face && h('button', { type: 'button', class: 'btn line', onclick: face }, 'Открыть по Face ID')));
  return box;
}

/* ---------- список ---------- */
async function home() {
  const pics = await Promise.all(docs.map(d => { const s = d.sides[0] || d.sides[1]; return s ? url(s.id) : ''; }));
  const changed = meta.changedAt > meta.backupAt && docs.length > 0;
  return h('section', { class: 'home dark' }, h('div', { class: 'bar' }, h('h1', {}, 'Документы'), iconBtn('gear', 'Настройки', () => go(settings))),
    DEMO ? h('p', { class: 'note' }, 'Пробная версия с нарисованными образцами. Всё пропадёт, когда закроете страницу, поэтому настоящие документы сюда не вносите.')
      : changed && h('div', { class: 'note' }, h('span', {}, h('b', {}, 'Сделайте копию.'), ' Без неё документы пропадут вместе с телефоном.'), h('button', { onclick: exportFile }, 'Сохранить')),
    docs.length ? h('div', { class: 'docs' }, docs.map((d, i) => { const T = TYPES[d.type], soon = expiry(d.f.until);
      return h('button', { class: 'doc', vars: { '--c': T.c, '--t': T.t }, 'data-id': d.id, onclick: e => { e.currentTarget.querySelector('.pic').style.viewTransitionName = 'card'; go(() => view(d.id), true); } },
        h('span', { class: 'cap' }, title(d), soon ? h('small', { class: 'soon' }, soon) : d.f.until && h('small', {}, 'до ' + ruDate(d.f.until))), h('span', { class: 'pic', style: 'display:block' }, pics[i] ? h('img', { src: pics[i], alt: '' }) : weave())); }))
      : h('div', { class: 'empty' }, rosette(), h('p', {}, 'Пока пусто. Начните с документа, который чаще всего спрашивают.')),
    h('div', { class: 'add' }, h('button', { class: 'btn', onclick: () => go(typesScreen) }, 'Сканировать документ')));
}
const typesScreen = () => h('section', { class: 'view dark' }, top('Что сканируем'), h('div', { class: 'types' }, Object.entries(TYPES).map(([k, T]) => h('button', { vars: { '--c': T.c, '--t': T.t }, onclick: () => scanNew(k) }, T.name, h('small', {}, T.ratio ? 'две стороны' : 'до двух страниц')))));

/* ---------- карта, которая переворачивается ---------- */
function flipCard(faces, labels, onEmpty) { // faces: [{src,w,h}|null, ...]
  const ar = faces[0] ? faces[0].w / faces[0].h : faces[1] ? faces[1].w / faces[1].h : CARD; let r = 0, x0 = 0, r0 = 0, moved = 0, on = false; const at = e => el.turned ? e.clientY : e.clientX;
  const side = () => Math.abs(Math.round(r / 180)) % 2, inner = h('span', { class: 'in', style: 'display:block' });
  const say = () => el.setAttribute('aria-label', labels[side()] + '. Нажмите, чтобы перевернуть'), set = v => { r = v; inner.style.setProperty('--r', r + 'deg'); };
  const turnTo = v => { set(v); say(); el.dispatchEvent(new CustomEvent('side', { detail: side() })); };
  const face = (f, i) => h('span', { class: 'face' + (i ? ' b' : ''), style: 'display:block' }, f ? h('img', { src: f.src, alt: labels[i], draggable: 'false' }) : [weave(), h('span', { class: 'blank' }, h('span', {}, onEmpty ? `Добавить: ${labels[i].toLowerCase()}` : 'Этой стороны нет'))]);
  const el = h('div', { class: 'flip', role: 'button', tabindex: '0', vars: { '--ar': ar },
    onpointerdown: e => { x0 = at(e); r0 = r; moved = 0; on = true; }, onpointermove: e => { if (!on) return; const d = at(e) - x0; if (Math.abs(d) > 6 && !moved) { moved = 1; el.classList.add('drag'); try { el.setPointerCapture(e.pointerId); } catch { } } if (moved) set(r0 + d / el.clientWidth * 200); },
    onpointerup: e => { if (!on) return; on = false; el.classList.remove('drag'); const d = at(e) - x0; if (moved) return turnTo(r0 + (Math.abs(d) > el.clientWidth * .18 ? Math.sign(d) * 180 : 0)); if (onEmpty && !faces[side()]) return onEmpty(side()); turnTo(r + 180); },
    onpointercancel: () => { on = false; el.classList.remove('drag'); set(r0); }, onkeydown: e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); if (onEmpty && !faces[side()]) return onEmpty(side()); turnTo(r + 180); } } }, inner);
  inner.append(face(faces[0], 0), face(faces[1], 1)); say(); el.flip = () => turnTo(r + 180); el.side = side; el.to = s => { if (side() !== s) turnTo(r + 180); }; return el;
}
const facesOf = d => Promise.all([0, 1].map(async i => d.sides[i] ? { src: await url(d.sides[i].id), w: d.sides[i].w, h: d.sides[i].h } : null));

async function view(id) {
  const d = docs.find(x => x.id === id); if (!d) return home(); const T = TYPES[d.type], faces = await facesOf(d);
  const card = flipCard(faces, T.sides, async i => { const s = await scanSide(T.sides[i], T.ratio); if (s) { await saveDoc(d, { [i]: s }); await show(() => view(id)); } }); card.style.viewTransitionName = 'card';
  const which = h('span', { class: 'sr', 'aria-live': 'polite' }, T.sides[0]); card.addEventListener('side', e => { which.textContent = T.sides[e.detail]; });
  const rows = [...T.f.filter(k => d.f[k]).map(k => { const soon = k === 'until' && expiry(d.f[k]), v = DATES.has(k) ? ruDate(d.f[k]) : d.f[k];
    return h('button', { class: 'row', 'aria-label': `${FIELDS[k]}: ${v}. Скопировать`, onclick: async () => { try { await navigator.clipboard.writeText(v); toast('Скопировано'); } catch { toast('Скопировать не вышло'); } } }, h('span', { class: 'k' }, FIELDS[k]), h('span', { class: 'v' + (WIDE.has(k) ? ' w' : '') }, v, soon && h('em', {}, soon))); }), d.f.note && h('div', { class: 'row' }, h('span', { class: 'k' }, 'Заметка'), h('span', { class: 'v w' }, d.f.note))].filter(Boolean);
  return h('section', { class: 'view split dark' }, top(title(d), iconBtn('edit', 'Изменить', () => go(() => edit({ ...d, f: { ...d.f } }, {})))),
    h('div', { class: 'stage' }, card, h('div', { class: 'acts' }, h('button', { class: 'pill', onclick: () => card.flip() }, icon('flip'), 'Перевернуть', which), h('button', { class: 'pill', onclick: () => fullScreen(faces, T.sides, card.side()) }, icon('full'), 'Во весь экран'))),
    h('div', { class: 'sheet' }, rows.length ? h('div', { class: 'rows' }, rows) : h('p', { class: 'hint' }, 'Впишите номер и срок действия: их можно будет скопировать, а сейф заранее напомнит, что документ истекает.'), h('button', { class: 'btn line', onclick: () => go(() => edit({ ...d, f: { ...d.f } }, {})) }, rows.length ? 'Изменить' : 'Вписать данные')));
}
function fullScreen(faces, labels, side) {
  let wl; const f = faces[side] || faces[0] || faces[1]; if (!f) return; const card = flipCard(faces, labels), ar = f.w / f.h, area = h('div', { class: 'big' }, card);
  const fit = () => { const W = area.clientWidth - 20, H = area.clientHeight - 20, rot = (ar > 1) !== (W > H) && Math.abs(ar - 1) > .15, w = rot ? Math.min(H, W * ar) : Math.min(W, H * ar); card.style.setProperty('--w', w + 'px'); card.style.rotate = rot ? '90deg' : ''; card.turned = rot; };
  const end = () => { onLock.delete(end); removeEventListener('resize', fit); wl?.release?.().catch(() => { }); box.remove(); }, cap = h('h2', {}, labels[side]); card.addEventListener('side', e => { cap.textContent = labels[e.detail]; });
  const box = h('div', { class: 'full', role: 'dialog', 'aria-label': 'Во весь экран', oncancel: end, onkeydown: e => e.key === 'Escape' && end() }, h('div', { class: 'bar' }, iconBtn('close', 'Закрыть', end), cap, iconBtn('flip', 'Перевернуть', () => card.flip())), area);
  onLock.add(end); over.append(box); fit(); card.to(side); addEventListener('resize', fit); card.focus({ preventScroll: true }); navigator.wakeLock?.request('screen').then(x => { wl = x; }).catch(() => { });
}

/* ---------- сохранение ---------- */
async function saveDoc(d, fresh = {}, gone = []) { // fresh: {номер стороны: {blob,w,h}}
  const id = d.id || C.uid(), sides = [...(d.sides || [null, null])], ops = [], old = [];
  for (const i in fresh) { const s = fresh[i], iid = C.uid(); if (sides[i]) old.push(sides[i].id); ops.push(['imgs', iid, { id: iid, ...await C.seal(key, new Uint8Array(await s.blob.arrayBuffer()), 'img:' + iid) }]); sides[i] = { id: iid, w: s.w, h: s.h }; }
  for (const i of gone) if (sides[i] && !fresh[i]) { old.push(sides[i].id); sides[i] = null; }
  const rec = { type: d.type, name: d.name || '', f: d.f || {}, sides, created: d.created || Date.now(), updated: Date.now() }; meta.changedAt = Date.now();
  await db.write([...ops, ...old.map(o => ['imgs', o, null]), ['docs', id, { id, ...await C.sealJson(key, rec, 'doc:' + id) }], ['meta', 'vault', meta]]);
  old.forEach(dropUrl); const i = docs.findIndex(x => x.id === id); if (i < 0) docs.push({ ...rec, id }); else docs[i] = { ...rec, id }; return id;
}
async function scanNew(type) {
  const T = TYPES[type], a = await scanSide(T.sides[0], T.ratio); if (!a) return; const b = await scanSide(T.sides[1], T.ratio, true); if (!key) return;
  await go(() => edit({ type, f: {}, sides: [null, null] }, b ? { 0: a, 1: b } : { 0: a }));
}
async function edit(d, fresh) {
  const T = TYPES[d.type], isNew = !d.id, tmp = [], holder = h('div', { class: 'stage' });
  const draw = async side => { const faces = await facesOf(d); for (const i in fresh) { const u = URL.createObjectURL(fresh[i].blob); tmp.push(u); faces[i] = { src: u, w: fresh[i].w, h: fresh[i].h }; }
    const redo = async i => { const s = await scanSide(T.sides[i], T.ratio); if (s) { fresh[i] = s; await draw(i); } }, card = flipCard(faces, T.sides, redo);
    holder.replaceChildren(card, h('div', { class: 'acts' }, h('button', { class: 'pill', type: 'button', onclick: () => card.flip() }, icon('flip'), 'Перевернуть'), h('button', { class: 'pill', type: 'button', onclick: () => redo(card.side()) }, 'Переснять'))); if (side) card.to(side); };
  await draw(0); const clean = () => { tmp.forEach(u => URL.revokeObjectURL(u)); onLock.delete(clean); }; onLock.add(clean);
  const inputs = T.f.map(k => h('label', { class: 'f', for: 'f-' + k }, FIELDS[k], h('input', { id: 'f-' + k, type: DATES.has(k) ? 'date' : k === 'phone' ? 'tel' : 'text', value: d.f[k] || '', maxlength: 120, autocomplete: 'off', autocapitalize: k === 'person' ? 'words' : ['number', 'pin', 'vin', 'plate', 'cats'].includes(k) ? 'characters' : 'sentences', spellcheck: 'false' })));
  const note = h('textarea', { id: 'f-note', maxlength: 1000, value: d.f.note || '' }), name = d.type === 'other' && h('input', { id: 'f-name', value: d.name || '', maxlength: 60, autocomplete: 'off', placeholder: 'Например, студенческий' }), save = h('button', { class: 'btn' }, 'Сохранить');
  return h('section', { class: 'view split dark' }, top(isNew ? T.name : 'Изменить'), holder, h('form', { class: 'sheet', onsubmit: async e => {
    e.preventDefault(); save.disabled = true; const f = {}; for (const k of T.f) { const v = document.getElementById('f-' + k).value.trim(); if (v) f[k] = v; } if (note.value.trim()) f.note = note.value.trim();
    try { const id = await saveDoc({ ...d, f, name: name ? name.value.trim() : '' }, fresh); clean(); if (isNew) { stack = []; stack.push(home); await go(() => view(id)); } else { stack.pop(); await show(() => view(id)); } toast('Сохранено'); }
    catch (x) { save.disabled = false; toast(x?.name === 'QuotaExceededError' ? 'На телефоне не хватает места' : 'Не получилось сохранить'); }
  } }, h('p', { class: 'hint' }, 'Поля необязательны. Заполните те, что нужны под рукой.'), name && h('label', { class: 'f', for: 'f-name' }, 'Название', name), inputs, h('label', { class: 'f', for: 'f-note' }, 'Заметка', note), h('div', { class: 'stackb' }, save,
    !isNew && h('button', { type: 'button', class: 'btn bad', onclick: async () => { if (!await ask({ title: `Удалить «${title(d)}»?`, text: 'Вернуть документ можно будет только из копии, если она есть.', yes: 'Удалить', bad: true })) return;
      meta.changedAt = Date.now(); await db.write([['docs', d.id, null], ...d.sides.filter(Boolean).map(s => ['imgs', s.id, null]), ['meta', 'vault', meta]]); d.sides.forEach(s => s && dropUrl(s.id)); docs = docs.filter(x => x.id !== d.id); clean(); toast('Удалено'); await home1(); } }, 'Удалить документ'))));
}

/* ---------- сканирование ---------- */
async function scanSide(label, ratio, optional) { // → {blob,w,h} или null
  for (; ;) { const shot = await takeShot(label, ratio, optional); if (!shot) return null; const flat = await cropShot(shot, label, ratio); if (flat === null) return null; if (flat) return { blob: await Scan.jpeg(flat), w: flat.width, h: flat.height }; }
}
const fileInput = (onshot, id) => h('input', { type: 'file', accept: 'image/*', class: 'sr', id, onclick: () => { picking = Date.now() + 300e3; }, onchange: async e => { const f = e.target.files[0]; e.target.value = ''; if (!f) return; try { onshot({ canvas: await Scan.toCanvas(f) }); } catch { toast('Не получилось открыть этот снимок'); } } });
function takeShot(label, ratio, optional) {
  return new Promise(res => {
    let stream, timer, video, found = null, dead = false;
    const end = v => { if (dead) return; dead = true; clearInterval(timer); stream?.getTracks().forEach(t => t.stop()); onLock.delete(gone); removeEventListener('resize', layout); box.remove(); res(v); }, gone = () => end(null);
    const body = h('div', { class: 'pickbox' }, h('p', {}, 'Включаю камеру')), foot = h('div', {}), box = h('div', { class: 'full', role: 'dialog', 'aria-label': label, oncancel: gone, onkeydown: e => e.key === 'Escape' && gone() }, h('div', { class: 'bar' }, iconBtn('close', 'Отмена', gone), h('h2', {}, label), h('span', { style: 'width:46px' })), body, foot);
    onLock.add(gone); over.append(box); const skip = optional && h('button', { class: 'r', onclick: gone }, 'Без неё');
    const plain = why => { body.replaceChildren(...[weave(), h('p', {}, why), h('label', { class: 'btn', for: 'shot' }, 'Снять или выбрать фото'), fileInput(end, 'shot'), optional && h('button', { class: 'btn line', style: 'max-width:400px', onclick: gone }, 'Без второй стороны')].filter(Boolean)); foot.replaceChildren(); };
    const cam = h('div', { class: 'cam' }), over2 = svg('svg', {}), tip = h('p', {}, 'Положите документ на тёмную ровную поверхность'); let fr = null;
    const layout = () => { const W = cam.clientWidth, H = cam.clientHeight, ar = ratio || .707, w = Math.min(W - 36, (H - 90) * ar), hh = w / ar; fr = [(W - w) / 2, (H - hh) / 2 - 12, w, hh]; const [x, y] = fr; over2.replaceChildren(svg('path', { class: 'mask', d: `M0 0H${W}V${H}H0ZM${x} ${y}h${w}v${hh}h${-w}Z` }), svg('rect', { class: 'frame', x, y, width: w, height: hh, rx: 14 })); };
    const toVideo = () => { const W = cam.clientWidth, H = cam.clientHeight, s = Math.max(W / video.videoWidth, H / video.videoHeight); return { s, dx: (W - video.videoWidth * s) / 2, dy: (H - video.videoHeight * s) / 2 }; };
    const cut = max => { const { s, dx, dy } = toVideo(), [x, y, w, hh] = fr, p = Math.min(w, hh) * .16, X = Math.max(0, (x - p - dx) / s), Y = Math.max(0, (y - p - dy) / s), W = Math.min(video.videoWidth - X, (w + 2 * p) / s), H = Math.min(video.videoHeight - Y, (hh + 2 * p) / s), k = Math.min(1, max / Math.max(W, H)), c = document.createElement('canvas');
      c.width = Math.round(W * k); c.height = Math.round(H * k); c.getContext('2d', { willReadFrequently: true }).drawImage(video, X, Y, W, H, 0, 0, c.width, c.height); return { c, box: [X * s + dx, Y * s + dy, W * s, H * s], quad: [[x, y], [x + w, y], [x + w, y + hh], [x, y + hh]].map(z => [((z[0] - dx) / s - X) / W, ((z[1] - dy) / s - Y) / H]) }; };
    const look = () => { if (dead || !video.videoWidth || document.hidden) return; const { c, box: b } = cut(360), q = Scan.detect(c, ratio); found = q; over2.querySelector('.found')?.remove(); if (q) over2.append(svg('polygon', { class: 'found', points: q.map(z => `${b[0] + z[0] * b[2]},${b[1] + z[1] * b[3]}`).join(' ') })); tip.textContent = q ? 'Края найдены, снимайте' : 'Уложите документ в рамку'; };
    if (!navigator.mediaDevices?.getUserMedia || DEMO) return plain('Снимите документ целиком, при ровном свете и без бликов. Края я найду.');
    picking = Date.now() + 120e3; navigator.mediaDevices.getUserMedia({ audio: false, video: { facingMode: { ideal: 'environment' }, width: { ideal: 3840 }, height: { ideal: 2160 } } }).then(async s => {
      if (dead) return s.getTracks().forEach(t => t.stop()); stream = s; video = h('video', { playsinline: true, muted: true, autoplay: true }); video.muted = true; video.srcObject = s; cam.append(video, over2, tip); body.replaceWith(cam);
      foot.replaceChildren(h('div', { class: 'shoot' }, h('label', { for: 'shot' }, 'Из фото'), h('button', { class: 'shut', 'aria-label': 'Снять', onclick: () => { if (!video.videoWidth) return; const { c, quad } = cut(2600); end({ canvas: c, quad: Scan.detect(c, ratio, true) || quad }); } }), skip || h('span', {})), fileInput(end, 'shot'));
      await video.play().catch(() => { }); layout(); addEventListener('resize', layout); timer = setInterval(look, 350);
    }).catch(() => { if (!dead) plain('Камера недоступна. Разрешите её в настройках или возьмите готовое фото.'); });
  });
}
function cropShot(shot, label, ratio0) { // → canvas, null: отмена, undefined: переснять
  return new Promise(res => {
    let src = shot.canvas, ratio = ratio0, q = shot.quad || Scan.detect(src, ratio, true) || [[.08, .08], [.92, .08], [.92, .92], [.08, .92]], fit = [0, 0, 1, 1];
    const area = h('div', { class: 'crop' }), art = svg('svg', {}), loupe = h('canvas', { class: 'loupe', width: 240, height: 240, hidden: true });
    const end = v => { onLock.delete(gone); removeEventListener('resize', lay); box.remove(); res(v); }, gone = () => end(null);
    const names = ['Левый верхний угол', 'Правый верхний угол', 'Правый нижний угол', 'Левый нижний угол'], dots = names.map((n, i) => h('button', { 'aria-label': n, type: 'button',
      onpointerdown: e => { e.preventDefault(); e.currentTarget.setPointerCapture(e.pointerId); e.currentTarget.on = [e.clientX - fit[0] - q[i][0] * fit[2], e.clientY - fit[1] - q[i][1] * fit[3]]; look(i); }, onpointermove: e => { const o = e.currentTarget.on; if (!o) return; q[i] = [clamp((e.clientX - o[0] - fit[0]) / fit[2]), clamp((e.clientY - o[1] - fit[1]) / fit[3])]; paint(); look(i); }, onpointerup: stop, onpointercancel: stop,
      onkeydown: e => { const d = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }[e.key]; if (d) { e.preventDefault(); q[i] = [clamp(q[i][0] + d[0] * .005), clamp(q[i][1] + d[1] * .005)]; paint(); } } }));
    function clamp(v) { return Math.min(1, Math.max(0, v)); } function stop(e) { e.currentTarget.on = null; loupe.hidden = true; }
    const look = i => { const x = loupe.getContext('2d'), X = q[i][0] * src.width, Y = q[i][1] * src.height, r = Math.max(src.width, src.height) * .045; x.fillStyle = '#05071c'; x.fillRect(0, 0, 240, 240); x.drawImage(src, X - r, Y - r, 2 * r, 2 * r, 0, 0, 240, 240); x.strokeStyle = '#ffb0c4'; x.lineWidth = 3; x.beginPath(); x.moveTo(120, 90); x.lineTo(120, 150); x.moveTo(90, 120); x.lineTo(150, 120); x.stroke(); loupe.hidden = false; loupe.style.top = '8px'; loupe.style[q[i][0] < .5 ? 'right' : 'left'] = '14px'; loupe.style[q[i][0] < .5 ? 'left' : 'right'] = 'auto'; };
    const paint = () => { const p = q.map(z => [fit[0] + z[0] * fit[2], fit[1] + z[1] * fit[3]]), W = area.clientWidth, H = area.clientHeight; dots.forEach((b, i) => { b.style.left = p[i][0] + 'px'; b.style.top = p[i][1] + 'px'; }); art.replaceChildren(svg('path', { class: 'out', d: `M0 0H${W}V${H}H0ZM${p.map(z => z.join(' ')).join('L')}Z` }), svg('polygon', { class: 'q', points: p.map(z => z.join()).join(' ') })); };
    const lay = () => { const W = area.clientWidth, H = area.clientHeight, k = Math.min((W - 40) / src.width, (H - 40) / src.height), w = src.width * k, hh = src.height * k; fit = [(W - w) / 2, (H - hh) / 2, w, hh]; src.style.cssText = `left:${fit[0]}px;top:${fit[1]}px;width:${w}px;height:${hh}px`; paint(); };
    const seg = h('div', { class: 'seg', role: 'group', 'aria-label': 'Форма документа' }, FORMATS.map(([v, n]) => h('button', { type: 'button', 'aria-pressed': String(v === ratio), onclick: e => { ratio = v; for (const b of seg.children) b.setAttribute('aria-pressed', String(b === e.currentTarget)); } }, n)));
    const ok = h('button', { class: 'btn', onclick: async () => { ok.disabled = true; ok.textContent = 'Выравниваю'; await wait(30); end(Scan.flatten(src, q, ratio)); } }, 'Готово');
    const box = h('div', { class: 'full', role: 'dialog', 'aria-label': 'Края документа', oncancel: gone, onkeydown: e => e.key === 'Escape' && gone() }, h('div', { class: 'bar' }, iconBtn('close', 'Отмена', gone), h('h2', {}, 'Проверьте края'), h('button', { class: 'icon', 'aria-label': 'Повернуть снимок', onclick: () => { const o = Scan.turn(src); q = Scan.order(q.map(z => [1 - z[1], z[0]]), o.width / o.height); src.replaceWith(o); src = o; lay(); } }, svg('svg', { viewBox: '0 0 24 24' }, svg('path', { d: 'M20 11a8 8 0 1 0-2.3 6.3M20 4v7h-7' })))),
      area, h('div', { class: 'tools' }, seg, h('div', { class: 'two' }, h('button', { class: 'btn line', onclick: () => end(undefined) }, 'Переснять'), ok)));
    area.append(src, art, ...dots, loupe); onLock.add(gone); over.append(box); lay(); addEventListener('resize', lay); ok.focus({ preventScroll: true });
  });
}

/* ---------- настройки и копия ---------- */
async function settings() {
  const canFace = !DEMO && await C.faceAvailable(), kept = !DEMO && await navigator.storage?.persisted?.().catch(() => false), last = meta.backupAt ? new Date(meta.backupAt).toLocaleDateString('ru-RU') : null;
  const again = () => show(settings), row = (t, s, onclick, extra, attrs) => h('button', { type: 'button', onclick, ...attrs }, h('span', {}, t, s && h('small', {}, s)), extra);
  return h('section', { class: 'view dark' }, top('Настройки'), h('div', { class: 'stage' }), h('div', { class: 'sheet' },
    DEMO && h('p', { class: 'hint' }, 'В пробной версии пароль, Face ID и копия отключены.'),
    !DEMO && h('div', { class: 'set' },
      canFace && row('Открывать по Face ID', 'Или по Touch ID и коду телефона', async () => { if (meta.face) { meta.face = null; await saveMeta(); return again(); } const m = await ask({ title: 'Введите пароль сейфа', field: 'Пароль', yes: 'Включить Face ID', check: p => checkPassword(p, true) }); if (m) { await turnFaceOn(m); again(); } }, h('span', { class: 'sw' }), { role: 'switch', 'aria-checked': String(!!meta.face) }),
      h('label', { class: 'f', for: 'lock' }, 'Закрывать, когда ушли из приложения', h('select', { id: 'lock', onchange: async e => { meta.lock = +e.target.value; await saveMeta(); toast('Сохранено'); } }, LOCKS.map(([v, n]) => h('option', { value: v, selected: meta.lock === v }, n)))),
      row('Сменить пароль', '', changePassword)),
    !DEMO && h('div', { class: 'set' }, row('Сохранить копию', last ? `Последняя: ${last}. Файл зашифрован вашим паролем` : 'Копии ещё нет. Файл зашифрован вашим паролем', async () => { await exportFile(); again(); }), h('label', { for: 'bak', style: 'cursor:pointer;display:grid;align-content:center;font-weight:560' }, 'Восстановить из копии', h('small', {}, 'Документы добавятся к тем, что уже есть')), h('input', { type: 'file', class: 'sr', id: 'bak', style: 'padding:0;min-height:0;border:0', accept: '.json,application/json,text/plain', onclick: () => { picking = Date.now() + 300e3; }, onchange: e => importInto(e.target) })),
    h('p', { class: 'hint' }, DEMO ? 'В полной версии документы хранятся только на телефоне, в зашифрованном виде.' : `Документы лежат только на этом телефоне.${kept ? '' : ' Система может очистить хранилище, если долго не открывать сейф, поэтому держите копию.'} Копия на экране не заменяет сам документ: примут ли её, решает тот, кто проверяет.`),
    !DEMO && h('div', { class: 'stackb' }, h('button', { class: 'btn line', onclick: lock }, 'Закрыть сейф'), h('button', { class: 'btn bad', onclick: async () => { if (!await ask({ title: 'Удалить все документы?', text: 'Сейф на этом телефоне исчезнет целиком. Вернуть его можно только из копии.', yes: 'Удалить всё', bad: true })) return; await db.clear(); key = null; docs = []; for (const u of urls.values()) URL.revokeObjectURL(u); urls.clear(); stack = []; gate(); } }, 'Удалить всё'))));
}
async function changePassword() {
  const m = await ask({ title: 'Текущий пароль', field: 'Пароль', yes: 'Дальше', check: p => checkPassword(p, true) }); if (!m) return;
  const p = await ask({ title: 'Новый пароль', text: 'Не меньше 8 знаков, лучше фраза из трёх-четырёх слов.', field: 'Новый пароль', yes: 'Дальше', check: async v => { const w = weak(v); if (w) throw { say: w }; return v; } }); if (!p) return;
  if (!await ask({ title: 'Повторите новый пароль', field: 'Новый пароль', yes: 'Сменить пароль', check: async v => { if (v !== p) throw { say: 'Пароли не совпали.' }; return true; } })) return;
  const salt = C.rnd(16); meta.pw = await C.wrap(m, await C.passwordKey(p, salt)); meta.salt = salt; meta.iter = C.ITER; meta.changedAt = Date.now(); await saveMeta(); toast('Пароль изменён. Старые копии открываются старым.');
}
const pack = r => ({ id: r.id, iv: C.b64(r.iv), ct: C.b64(r.ct) }), unpack = r => { if (!/^[0-9a-f]{24}$/.test(r?.id)) throw 0; return { id: r.id, iv: C.unb64(r.iv), ct: C.unb64(r.ct) }; };
async function exportFile() {
  const all = await Promise.all(['docs', 'imgs'].map(s => db.all(s))), n = new Date(), name = `seif-${n.getFullYear()}-${String(n.getMonth() + 1).padStart(2, '0')}-${String(n.getDate()).padStart(2, '0')}.json`;
  const text = JSON.stringify({ app: 'lichny-seif', v: 1, salt: C.b64(meta.salt), iter: meta.iter, pw: { iv: C.b64(meta.pw.iv), ct: C.b64(meta.pw.ct) }, docs: all[0].map(pack), imgs: all[1].map(pack) }), file = new File([text], name, { type: 'application/json' }); picking = Date.now() + 300e3;
  try { if ((IOS || /Android/.test(navigator.userAgent)) && navigator.canShare?.({ files: [file] })) await navigator.share({ files: [file] }); else { const a = h('a', { href: URL.createObjectURL(file), download: name }); a.click(); setTimeout(() => URL.revokeObjectURL(a.href), 6e4); } }
  catch (e) { if (e?.name !== 'AbortError') toast('Не получилось сохранить копию'); return; } finally { picking = 0; }
  meta.backupAt = Date.now(); await saveMeta(); toast('Копия готова'); if (stack.at(-1) === home) show(home);
}
async function readBackup(file) {
  try { const j = JSON.parse(await file.text()); if (j.app !== 'lichny-seif' || j.v !== 1 || !(j.iter >= 100000 && j.iter <= 5e6)) throw 0; return { salt: C.unb64(j.salt), iter: j.iter, pw: { iv: C.unb64(j.pw.iv), ct: C.unb64(j.pw.ct) }, docs: j.docs.map(unpack), imgs: j.imgs.map(unpack) }; }
  catch { toast('Это не копия сейфа или файл повреждён'); return null; }
}
const askBackup = b => { let pass; return ask({ title: 'Пароль от копии', text: 'Тот, что был у сейфа, когда вы её сохраняли.', field: 'Пароль', yes: 'Восстановить', check: async p => { const k = await C.unwrap(b.pw, await C.passwordKey(p, b.salt, b.iter)); pass = p; return k; } }).then(k => k && { k, pass }); };
async function merge(b, k) { // каждую запись расшифровываем ключом копии и шифруем своим
  let n = 0, bad = 0; const imgs = new Map(b.imgs.map(r => [r.id, r]));
  for (const r of b.docs) try {
    const d = await C.openJson(k, r, 'doc:' + r.id); if (!TYPES[d.type] || !Array.isArray(d.sides)) throw 0; const mine = docs.find(x => x.id === r.id); if (mine && mine.updated >= d.updated) continue; const ops = [], old = (mine?.sides || []).filter(Boolean).map(s => s.id);
    for (const s of d.sides) if (s) { if (!imgs.has(s.id)) throw 0; ops.push(['imgs', s.id, { id: s.id, ...await C.seal(key, await C.open(k, imgs.get(s.id), 'img:' + s.id), 'img:' + s.id) }]); }
    const keep = new Set(d.sides.filter(Boolean).map(s => s.id)); await db.write([...old.filter(o => !keep.has(o)).map(o => ['imgs', o, null]), ...ops, ['docs', r.id, { id: r.id, ...await C.sealJson(key, d, 'doc:' + r.id) }]]); old.forEach(dropUrl); n++;
  } catch { bad++; }
  await loadDocs(); toast(bad ? `Восстановлено: ${n}. Повреждено: ${bad}` : n ? `Восстановлено документов: ${n}` : 'Новых документов в копии нет');
}
async function importInto(input) { const f = input.files[0]; input.value = ''; const b = f && await readBackup(f); if (!b) return; const a = await askBackup(b); if (!a) return; await merge(b, a.k); meta.changedAt = Date.now(); await saveMeta(); await home1(); }
function restoreNew() { // новый телефон: сейф создаётся с паролем от копии
  const i = h('input', { type: 'file', accept: '.json,application/json,text/plain', class: 'sr', onchange: async () => { const b = i.files[0] && await readBackup(i.files[0]); i.remove(); if (!b) return; const a = await askBackup(b); if (!a) return; await makeVault(a.pass); docs = []; await merge(b, a.k); meta.backupAt = Date.now(); await saveMeta(); await home1(); } }); document.body.append(i); i.click();
}

/* ---------- запуск ---------- */
veil.append(rosette());
if (!window.isSecureContext || !crypto.subtle) app.append(h('section', { class: 'gate' }, h('h1', {}, 'Нужен защищённый адрес'), h('p', { class: 't' }, 'Сейф работает только по https: без него браузер не даёт шифровать.')));
else if (DEMO) { await makeVault('пробная версия'); const { samples } = await import('./demo.js'); for (const s of await samples()) await saveDoc(s.doc, s.sides); await home1(); }
else gate().catch(() => { app.append(h('section', { class: 'gate' }, h('h1', {}, 'Хранилище недоступно'), h('p', { class: 't' }, 'Похоже, включён частный режим браузера. Откройте сейф в обычном окне.'))); });
if (!DEMO && 'serviceWorker' in navigator) navigator.serviceWorker.register('sw.js').catch(() => { });
