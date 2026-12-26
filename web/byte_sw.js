// Byte web: keeps the app shell for offline start; always fresh when online.
// © 2026 Apurba Laskar
//
// Lite loading, same freshness where it matters:
// - code and pages (html / js / wasm / json from our own origin):
//   network-first with no-store, exactly as before, so a new Byte is
//   never stuck behind an old cache; the cache is only the offline net.
// - pictures and fonts that never change under the same name (icons,
//   favicon, splash art, gstatic canvaskit/fonts): cache-first, so a
//   repeat open paints the splash and starts the engine without
//   re-downloading them. A changed icon ships under the new cache name
//   below, which drops the old cache on activate.
const CACHE = 'byte-shell-v3';
const STATIC_RE = /\.(?:png|jpe?g|webp|gif|svg|ico|woff2?|ttf)$/i;
self.addEventListener('install', (e) => self.skipWaiting());
self.addEventListener('activate', (e) => e.waitUntil((async () => {
  for (const k of await caches.keys()) if (k !== CACHE) await caches.delete(k);
  await self.clients.claim();
})()));
self.addEventListener('fetch', (e) => {
  const r = e.request;
  if (r.method !== 'GET') return;
  const u = new URL(r.url);
  const immutable = u.hostname === 'www.gstatic.com' || u.hostname === 'fonts.gstatic.com';
  const shell = u.origin === self.location.origin;
  if (!immutable && !shell) return; // music, covers, the web server: straight to the network
  if (r.headers.has('range')) return;
  const cacheFirst = immutable || (shell && STATIC_RE.test(u.pathname));
  e.respondWith((async () => {
    const c = await caches.open(CACHE);
    if (cacheFirst) {
      const hit = await c.match(r);
      if (hit) return hit;
    }
    try {
      const res = await fetch(r, shell && !cacheFirst ? { cache: 'no-store' } : undefined);
      if (res.ok && (res.type === 'basic' || res.type === 'cors')) {
        // waitUntil: the write must finish even if the page moves on,
        // otherwise the offline shell silently never lands.
        e.waitUntil(c.put(r, res.clone()).catch(() => {}));
      }
      return res;
    } catch (err) {
      const hit = await c.match(r, { ignoreSearch: shell });
      if (hit) return hit;
      // Offline open of the app itself: the cached shell page.
      if (r.mode === 'navigate') {
        const shellPage = await c.match('index.html', { ignoreSearch: true });
        if (shellPage) return shellPage;
      }
      throw err;
    }
  })());
});
