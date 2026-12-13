// TrustPay installability service worker (root scope).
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
// UPDATE SAFETY
// -------------
// Network pass-through only: nothing is cached, every same-origin GET
// goes to the network, so users always get the latest deploy and can
// never be pinned to a stale app shell. skipWaiting + clients.claim
// make a new version of this worker take over immediately.
//
// FCM PUSH IS UNAFFECTED
// ----------------------
// Background push uses web/firebase-messaging-sw.js, registered by the
// Firebase SDK under its own /firebase-cloud-messaging-push-scope.
// Different scope, different registration: the two coexist.

self.addEventListener('install', () => {
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(self.clients.claim());
});

self.addEventListener('fetch', (event) => {
  // Only same-origin GETs (page navigations and app assets) pass
  // through this worker. Cross-origin requests (Firebase, CanvasKit
  // CDN, fonts) and non-GET requests (Firestore writes) go direct,
  // exactly as they did before this worker existed.
  if (event.request.method !== 'GET') return;
  let url;
  try {
    url = new URL(event.request.url);
  } catch (e) {
    return;
  }
  if (url.origin !== self.location.origin) return;
  event.respondWith(fetch(event.request));
});
