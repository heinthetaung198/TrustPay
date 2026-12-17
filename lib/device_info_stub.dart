import 'dart:math';

import 'device_info.dart';

String? _id;

DeviceInfo currentDeviceInfo() {
  _id ??= List.generate(
          16, (_) => 'abcdefghijklmnopqrstuvwxyz0123456789'[Random().nextInt(36)])
      .join();
  return DeviceInfo(deviceId: _id!, standalone: false, userAgent: '');
}

void updateFcmServiceWorker() {}
