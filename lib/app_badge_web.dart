import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Web: navigator.setAppBadge(count) / clearAppBadge() for the
/// installed PWA's home-screen icon. Guarded — browsers without
/// the Badging API (Firefox, uninstalled tab) simply have no
/// such method, and some require notification permission; every
/// failure is swallowed, the in-app badges still show.
void setAppBadgeCount(int count) {
  try {
    final navigator = globalContext.getProperty('navigator'.toJS) as JSObject?;
    if (navigator == null) return;
    if (count > 0) {
      navigator.callMethod('setAppBadge'.toJS, count.toJS);
    } else {
      navigator.callMethod('clearAppBadge'.toJS);
    }
  } catch (_) {
    // Badging unsupported/blocked: in-app badges carry it.
  }
}
