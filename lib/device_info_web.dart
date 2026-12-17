import 'dart:html' as html;
import 'dart:math';

import 'device_info.dart';

const _key = 'trustpay_device_id_v1';

String _deviceId() {
  try {
    final stored = html.window.localStorage[_key];
    if (stored != null && stored.length >= 8) return stored;
    final id = List.generate(20,
            (_) => 'abcdefghijklmnopqrstuvwxyz0123456789'[Random.secure().nextInt(36)])
        .join();
    html.window.localStorage[_key] = id;
    return id;
  } catch (_) {
    return 'web-unknown';
  }
}

DeviceInfo currentDeviceInfo() {
  var standalone = false;
  try {
    standalone =
        html.window.matchMedia('(display-mode: standalone)').matches;
  } catch (_) {}
  var ua = '';
  try {
    ua = html.window.navigator.userAgent;
  } catch (_) {}
  return DeviceInfo(
    deviceId: _deviceId(),
    standalone: standalone,
    userAgent: ua.length > 200 ? ua.substring(0, 200) : ua,
  );
}

void updateFcmServiceWorker() {
  try {
    final sw = html.window.navigator.serviceWorker!;
    // FCM worker scope; getRegistration resolves null when the
    // worker was never registered (permission not granted yet).
    sw
        .getRegistration('/firebase-cloud-messaging-push-scope')
        .then((reg) => reg.update())
        .catchError((_) => null);
  } catch (_) {
    // Update check is best-effort only.
  }
}
