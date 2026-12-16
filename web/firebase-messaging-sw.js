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

// Background message (app closed / in background):
// show a notification from the payload. Senders should put
// notification.title / notification.body in the message, and may add
// data.url (e.g. "/#/escrow") to deep-link the tap target.
messaging.onBackgroundMessage((payload) => {
  // Messages WITH a notification payload (everything the
  // Cloud Functions sender sends) are displayed automatically
  // by the FCM SDK, using the webpush.notification options
  // from the sender — vibrate pattern, silent:false, tag,
  // renotify — so the phone rings with its default sound and
  // buzzes. Showing another notification here would duplicate
  // every alert, so only data-only messages are shown below.
  // (Web push cannot play a custom sound file; the sound is
  // the phone/browser default for this site/app.)
  if (payload.notification) return;
  const data = payload.data || {};
  const title = data.title || 'TrustPay';
  const options = {
    body: data.body || '',
    // Icon verified present at web/icons/Icon-192.png (2026-12-06).
    icon: '/icons/Icon-192.png',
    badge: '/icons/Icon-192.png',
    // Mirror the sender's alert options: buzz twice, never
    // silent, and re-alert when a same-tag notification is
    // replaced by a newer message for the same order.
    vibrate: [200, 100, 200],
    silent: false,
    renotify: true,
    tag: data.tag || 'trustpay-update',
    data: {
      url: data.url || '/',
    },
  };
  return self.registration.showNotification(title, options);
});

// Tapping the notification: focus the app tab if it is already open,
// otherwise open the app (at data.url when the sender provided one).
self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const url =
    (event.notification.data && event.notification.data.url) || '/';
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
