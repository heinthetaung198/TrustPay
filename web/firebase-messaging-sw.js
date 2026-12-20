// TrustPay — Firebase Cloud Messaging service worker (web push).
//
// WHAT THIS IS
// -------------
// This file handles push notifications while the TrustPay PWA is closed
// or in the background. The Firebase JS SDK (compat builds, loaded via
// importScripts below) registers it and delivers background messages to
// `messaging.onBackgroundMessage()` below, which shows a notification.
//
// LOCATION — DO NOT MOVE OR RENAME
// ---------------------------------
// This file MUST live at the root of the served site:
//   web/firebase-messaging-sw.js  ->  https://trustpay-ashen.vercel.app/firebase-messaging-sw.js
// `flutter build web` copies everything in web/ to the build output root,
// so this file is already in the right place. Firebase looks for exactly
// this filename at the site root by default; renaming it breaks background
// push unless the Dart code passes an explicit serviceWorkerRegistration
// to getToken(). It is separate from Flutter's own
// flutter_service_worker.js (which only caches the app) — the two
// registrations coexist and do not interfere with each other.
//
// !!! REAL CONFIG — from the Firebase console !!!
// -------------------------------------------------
// Project monaddailynews ("MonadDailyNews", Blaze plan). Moved from
// trustpay-7a6e2 on 2026-12-06. These are PUBLIC
// client config values, safe to ship. The VAPID key lives in the Dart
// code (see fcm.md), NOT in this file. Do NOT put any server key,
// service-account key, or secret in this file — it is shipped to
// every visitor's browser.

importScripts(
  'https://www.gstatic.com/firebasejs/10.13.2/firebase-app-compat.js'
);
importScripts(
  'https://www.gstatic.com/firebasejs/10.13.2/firebase-messaging-compat.js'
);

firebase.initializeApp({
  apiKey: 'AIzaSyCxDwhWMguSKA8OOWhaWyiHB8wEJ0uXM-k',
  authDomain: 'monaddailynews.firebaseapp.com',
  projectId: 'monaddailynews',
  storageBucket: 'monaddailynews.firebasestorage.app',
  messagingSenderId: '676610039861',
  appId: '1:676610039861:web:e410325f2aa89bb3ac917c',
});

const messaging = firebase.messaging();

// Same-origin allowlist for notification click URLs (re-audit
// FCM SW): a payload URL must never open an external site
// (phishing via a forged/compromised sender). Relative paths
// and absolute URLs on THIS origin pass (path+query+hash
// only); everything else — external, protocol-relative,
// javascript:/data:, backslash tricks — falls back to '/'.
function safeNotificationUrl(raw) {
  try {
    const url = new URL(raw || '/', self.location.origin);
    if (url.origin !== self.location.origin) return '/';
    return url.pathname + url.search + url.hash;
  } catch (e) {
    return '/';
  }
}

// Take over promptly when a fixed worker ships, instead of
// waiting for every tab to close (a stale worker can keep
// swallowing notifications). Compat SDK stays 10.13.2: it is
// the version verified live on Gary's phone; aligning with
// the page SDK is not worth an unverified jump.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => {
  event.waitUntil(self.clients.claim());
});

// Background message (app closed / in background): the
// Cloud Functions sender sends DATA-ONLY messages (title,
// body, url, tag all in data) and this worker is the single
// display path. (2026-12-16: notification-payload messages
// relying on SDK auto-display logged FCM success but showed
// nothing on Gary's phone, while a manual console test
// arrived — hence data-only + showNotification here, with
// vibrate/silent:false/renotify so it rings with the phone
// default sound and buzzes. Web push cannot play a custom
// sound file.)
messaging.onBackgroundMessage((payload) => {
  // A notification payload (e.g. manual Firebase console
  // test) is auto-displayed by the SDK; showing it again
  // here would duplicate it.
  if (payload.notification) return;
  const data = payload.data || {};
  const title = data.title || 'TrustPay';
  const options = {
    body: data.body || '',
    // Icon verified present at web/icons/Icon-192.png (2026-12-06).
    icon: '/icons/Icon-192.png',
    badge: '/icons/Icon-192.png',
    // Buzz twice, never silent, and re-alert when a
    // same-tag notification is replaced by a newer message
    // for the same order.
    vibrate: [200, 100, 200],
    silent: false,
    renotify: true,
    // Stay in the shade until dismissed — a missed alert for
    // a money order must not auto-expire unseen.
    requireInteraction: true,
    tag: data.tag || 'trustpay-update',
    data: {
      url: safeNotificationUrl(data.url),
    },
  };
  return self.registration.showNotification(title, options).catch(() =>
    // Minimal retry: if rich options (vibrate/requireInteraction)
    // are rejected on some browser, still show something.
    self.registration.showNotification(title, {
      body: options.body,
      icon: options.icon,
      tag: options.tag,
      data: options.data,
    })
  );
});

// Tapping the notification: focus the app tab if it is already open,
// otherwise open the app (at data.url when the sender provided one).
self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  // Re-validate at click time too: notifications stored by an
  // older worker may carry an unchecked URL.
  const url = safeNotificationUrl(
    event.notification.data && event.notification.data.url
  );
  event.waitUntil(
    self.clients
      .matchAll({ type: 'window', includeUncontrolled: true })
      .then((clientList) => {
        for (const client of clientList) {
          if ('focus' in client) return client.focus();
        }
        if (self.clients.openWindow) return self.clients.openWindow(url);
      })
  );
});
