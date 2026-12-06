// TrustPay Firebase config — REAL values from the Firebase console.
// Project: trustpay-7a6e2 ("TrustPay", Spark plan, no billing), web app
// "TrustPay Web". These are PUBLIC client config values (safe to commit
// — this is what `flutterfire configure` generates). Admin account is
// arn0ld190487@gmail.com (project owner); see backend-schema.md.

import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Default [FirebaseOptions] for use with your Firebase apps.
///
/// Example:
/// ```dart
/// import 'firebase_options.dart';
/// // ...
/// await Firebase.initializeApp(
///   options: DefaultFirebaseOptions.currentPlatform,
/// );
/// ```
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
      case TargetPlatform.windows:
      case TargetPlatform.linux:
      case TargetPlatform.fuchsia:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for '
          'this platform — only web is configured (placeholder).',
        );
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyBQXP5aH-ohsIzSghaEj09E6V_J6Ypjfzk',
    appId: '1:907712441744:web:48304e28c7fb6d82ce9715',
    messagingSenderId: '907712441744',
    projectId: 'trustpay-7a6e2',
    authDomain: 'trustpay-7a6e2.firebaseapp.com',
    storageBucket: 'trustpay-7a6e2.firebasestorage.app',
    measurementId: 'G-7QSBQ7RG4R',
  );
}
