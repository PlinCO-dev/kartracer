// Fresh files when online, the last good copy when not. The Godot game is left alone: it is large, and
// browsers that opened this game when it had the main address still run this for the whole site.
const C = 'kartracer-v1';
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (e) => e.waitUntil(self.clients.claim()));
self.addEventListener('fetch', (e) => {
  const u = new URL(e.request.url); if (e.request.method !== 'GET' || u.origin !== location.origin || /^\/(api|godot|play)(\/|$)/.test(u.pathname)) return;
  e.respondWith(fetch(e.request).then((r) => { if (r.ok) { const c = r.clone(); caches.open(C).then((k) => k.put(e.request, c)); } return r; }).catch(() => caches.match(e.request)));
});
