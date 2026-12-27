// TrustPay service worker (root scope): installability + fast repeat loads.
//
// WHY THIS EXISTS
// ---------------
// Chrome only treats a site as an installable PWA (firing
// beforeinstallprompt and showing "Install app") when a service worker
// with a fetch handler controls the start URL. Current Flutter stable
// no longer generates one: flutter_service_worker.js is a
// self-unregistering cleanup stub with no fetch handler, so without
// this file TrustPay can never be installed from Chrome. This worker
// is registered from web/index.html at root scope. In production
// builds vercel-build.sh also copies this file over
// build/web/flutter_service_worker.js, so Flutter's
// self-unregistering stub (which reloads clients on activate) is
// never served and can never fight this registration.
//
// FAST REPEAT LOADS (2026-12-25, Gary: loading page too slow)
// ------------------------------------------------------------
// main.dart.js is ~3.5MB (~1MB brotli) and Vercel serves it with
// Cache-Control: max-age=0, must-revalidate, so every app open used
// to re-download/revalidate the whole bundle over mobile data before
// the first frame. Now the app-shell JS + static assets use
// stale-while-revalidate: serve the cached copy instantly, fetch a
// fresh copy in the background, and the NEXT open runs the new
// deploy. A deploy therefore reaches an installed user one open
// later — never pinned forever. Navigations (index.html, the
// install gate) are always network-first so gate/loading fixes
// apply immediately. tp-sw.js itself and firebase-messaging-sw.js
// are never cached.
//
// FCM PUSH IS UNAFFECTED
// ----------------------
// Background push uses web/firebase-messaging-sw.js, registered by the
// Firebase SDK under its own /firebase-cloud-messaging-push-scope.
// Different scope, different registration: the two coexist.

var TP_CACHE = 'tp-shell-v1';
function tpCacheable(pathname) {
  return (
    pathname === '/main.dart.js' ||
    pathname === '/flutter_bootstrap.js' ||
    pathname.indexOf('/assets/') === 0 ||
    pathname.indexOf('/icons/') === 0 ||
    pathname === '/manifest.json' ||
    pathname === '/favicon.png'
  );
}

self.addEventListener('install', () => {
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches
      .keys()
      .then((keys) =>
        Promise.all(
          keys.filter((k) => k !== TP_CACHE).map((k) => caches.delete(k))
        )
      )
      .then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', (event) => {
  if (event.request.method !== 'GET') return;
  let url;
  try {
    url = new URL(event.request.url);
  } catch (e) {
    return;
  }
  // Cross-origin (Firebase, CanvasKit CDN, fonts, rates) goes direct.
  // CanvasKit already ships with a 1-year cache from gstatic.
  if (url.origin !== self.location.origin) return;

  if (!tpCacheable(url.pathname)) {
    // Navigations / index.html / service workers: network only,
    // so the install gate and this worker always update at once.
    event.respondWith(fetch(event.request));
    return;
  }

  // Stale-while-revalidate for the app shell.
  event.respondWith(
    caches.open(TP_CACHE).then((cache) =>
      cache.match(event.request).then((cached) => {
        var network = fetch(event.request)
          .then((response) => {
            if (response && response.ok) {
              cache.put(event.request, response.clone());
            }
            return response;
          })
          .catch(() => cached);
        return cached || network;
      })
    )
  );
});
