// Хранилище на телефоне (IndexedDB). В пробной версии всё живёт в памяти и исчезает.
const STORES = ['meta', 'docs', 'imgs'];
function memory() {
  const m = Object.fromEntries(STORES.map(s => [s, new Map()]));
  return { get: async (s, k) => m[s].get(k), all: async s => [...m[s].values()], write: async ops => { for (const [s, k, v] of ops) v === null ? m[s].delete(k) : m[s].set(k, v); }, clear: async () => STORES.forEach(s => m[s].clear()) };
}
const done = r => new Promise((ok, no) => { r.onsuccess = () => ok(r.result); r.onerror = () => no(r.error); });
function indexed() {
  const ready = new Promise((ok, no) => { const r = indexedDB.open('safe', 1); r.onupgradeneeded = () => STORES.forEach(s => r.result.createObjectStore(s)); r.onsuccess = () => ok(r.result); r.onerror = () => no(r.error); });
  const tx = async (mode, fn) => { const t = (await ready).transaction(STORES, mode); const end = new Promise((ok, no) => { t.oncomplete = ok; t.onerror = t.onabort = () => no(t.error); }); const v = await fn(t); await end; return v; };
  return {
    get: (s, k) => tx('readonly', t => done(t.objectStore(s).get(k))), all: s => tx('readonly', t => done(t.objectStore(s).getAll())),
    // все изменения одной операции пишутся разом: либо сохранилось всё, либо ничего
    write: ops => tx('readwrite', t => { for (const [s, k, v] of ops) v === null ? t.objectStore(s).delete(k) : t.objectStore(s).put(v, k); }),
    clear: () => tx('readwrite', t => { for (const s of STORES) t.objectStore(s).clear(); }),
  };
}
export const makeDb = demo => demo ? memory() : indexed();
