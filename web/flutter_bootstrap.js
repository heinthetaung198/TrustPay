// Custom Flutter bootstrap: deliberately NO serviceWorkerSettings.
//
// Flutter's generated bootstrap registers flutter_service_worker.js
// (now a self-unregistering stub whose activate handler unregisters
// and reloads clients) whenever the origin already has a service
// worker registration. TrustPay registers its own installability
// worker (web/tp-sw.js) from index.html, so the generated bootstrap
// replaced it with the stub, the stub unregistered + reloaded the
// page, index.html re-registered tp-sw, and the site reloaded every
// ~3 seconds. Calling load() with no serviceWorkerSettings keeps
// Flutter away from service workers entirely: tp-sw.js is the one
// stable root registration. Do not add serviceWorkerSettings here.
{{flutter_js}}
{{flutter_build_config}}
_flutter.loader.load();
