// Приложение открывается без интернета. Меняете любой файл: поднимите номер версии.
const V = 'safe-1';
const FILES = ['./', 'index.html', 'style.css', 'manifest.webmanifest', 'js/app.js', 'js/crypto.js', 'js/db.js', 'js/scan.js', 'js/art.js',
  'fonts/onest-cyrillic-wght-normal.woff2', 'fonts/onest-latin-wght-normal.woff2', 'fonts/martian-mono-cyrillic-wght-normal.woff2', 'fonts/martian-mono-latin-wght-normal.woff2', 'icons/180.png', 'icons/192.png', 'icons/512.png'];
self.addEventListener('install', e => e.waitUntil(caches.open(V).then(c => c.addAll(FILES.map(f => new Request(f, { cache: 'reload' })))).then(() => self.skipWaiting())));
self.addEventListener('activate', e => e.waitUntil(caches.keys().then(k => Promise.all(k.filter(n => n.startsWith('safe-') && n !== V).map(n => caches.delete(n)))).then(() => self.clients.claim())));
self.addEventListener('fetch', e => { if (e.request.method === 'GET' && new URL(e.request.url).origin === location.origin) e.respondWith(caches.match(e.request, { ignoreSearch: true }).then(r => r || fetch(e.request))); });
