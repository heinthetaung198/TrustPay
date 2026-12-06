// TrustPay Firebase config — REAL values from the Firebase console.
// Project: monaddailynews ("MonadDailyNews", Blaze plan), web app
// "TrustPay Web". Moved from trustpay-7a6e2 (Spark) on 2026-12-06;
// old project kept as backup. These are PUBLIC client config values (safe to commit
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
    apiKey: 'AIzaSyCxDwhWMguSKA8OOWhaWyiHB8wEJ0uXM-k',
    appId: '1:676610039861:web:e410325f2aa89bb3ac917c',
    messagingSenderId: '676610039861',
    projectId: 'monaddailynews',
    authDomain: 'monaddailynews.firebaseapp.com',
    databaseURL:
        'https://monaddailynews-default-rtdb.asia-southeast1.firebasedatabase.app',
    storageBucket: 'monaddailynews.firebasestorage.app',
    measurementId: 'G-D7YWSQKF60',
  );
}
