import 'notification_sound_stub.dart'
    if (dart.library.html) 'notification_sound_web.dart'
    as impl;

/// Audible alert for a foreground push notification.
///
/// Background/closed notifications ring with the phone's
/// default sound (web push cannot play a custom sound file —
/// see functions/lib/logic.js webPushConfig), but while the
/// app is open no system notification is shown, only the
/// in-app banner. So the banner also plays a short chime and
/// vibrates. Web uses WebAudio; every other platform (and
/// tests) is a no-op. Failures are swallowed: a blocked
/// autoplay policy must never break the banner.
void playNotificationSound() => impl.playNotificationSound();

/// Unlocks audio on the first user interaction so a later
/// chime is allowed by the browser autoplay policy. Call
/// once at app start; no-op off web.
void primeNotificationSound() => impl.primeNotificationSound();
