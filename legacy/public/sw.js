// Spytify Mobile PWA Service Worker
const CACHE_NAME = 'spytify-mobile-v1';

self.addEventListener('install', (e) => {
  self.skipWaiting();
});

self.addEventListener('activate', (e) => {
  e.waitUntil(self.clients.claim());
});

self.addEventListener('fetch', (e) => {
  try {
    const req = e.request;
    const url = new URL(req.url);
    if (
      req.method !== 'GET' ||
      req.headers.has('range') ||
      req.destination === 'audio' ||
      req.destination === 'video' ||
      url.origin !== self.location.origin ||
      url.pathname.startsWith('/api/')
    ) {
      return;
    }
    e.respondWith(
      fetch(req).catch(async () => {
        const cached = await caches.match(req);
        return cached || Response.error();
      })
    );
  } catch {
    return;
  }
});
