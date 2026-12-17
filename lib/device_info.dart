import 'device_info_stub.dart'
    if (dart.library.html) 'device_info_web.dart' as impl;

/// Per-device identity for FCM tokens. One user may sign in on
/// several phones/browsers; each keeps its own token doc under
/// fcmTokens/{uid}/devices/{deviceId} so a second device no
/// longer overwrites (and silently kills) the first device's
/// push. deviceId is stable per browser via localStorage.
class DeviceInfo {
  final String deviceId;
  final bool standalone;
  final String userAgent;
  const DeviceInfo({
    required this.deviceId,
    required this.standalone,
    required this.userAgent,
  });
}

DeviceInfo currentDeviceInfo() => impl.currentDeviceInfo();

/// Best-effort update check for the FCM service worker on app
/// open, so a fixed worker replaces a stale one promptly
/// instead of waiting for the browser's own schedule. Never
/// throws; no-op off web.
void updateFcmServiceWorker() => impl.updateFcmServiceWorker();
