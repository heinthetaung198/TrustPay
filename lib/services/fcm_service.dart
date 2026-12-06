// TrustPay push — Firebase Cloud Messaging, web push first
// (see fcm.md). The service worker (web/firebase-messaging-sw.js)
// and the real firebaseConfig + VAPID key are wired (Phase 2,
// project monaddailynews, Blaze plan). Automated sending still needs Cloud
// Functions — see fcm.md §3; until then, test pushes come
// from the Firebase console.
//
// API NOTE — firebase_messaging 17.x (the pinned version) changed
// the registration flow: getToken()/onTokenRefresh are DEPRECATED
// (onTokenRefresh is even a no-op stream on web). The current
// flow is register(vapidKey:) + onRegistered, and what
// onRegistered emits is the Firebase Installation ID (FID), not
// the old FCM registration token. The FID is what is stored in
// fcmTokens/{uid}.token (backend-schema.md §2.6): FCM's HTTP v1
// API accepts an FID as the direct-send target in the same
// `token` field the Cloud Function will use, so the stored shape
// is unchanged — only the value's kind changed. If a future
// Firebase version restores classic tokens, swap [register] back
// to getToken() here; nothing else changes.
//
// Permission flow (fcm.md §1): NEVER ask on first load. The
// permission prompt is requested once, after the first successful
// sign-in (this service listens to [AuthService.authStateChanges]
// and asks then), or when the user taps the bell button in the
// escrow chat (which calls [requestPermissionAndStoreToken]
// directly). At most once per device unless the user taps the
// bell again.
//
// Token storage: fcmTokens/{uid} {token, platform, updatedAt}
// (backend-schema.md §2.6). A new registration id re-stores the
// token. Foreground messages arrive on [foregroundMessages] (and
// in [lastMessage]); the service shows no UI itself — the UI
// decides what to do with them (in-app banner/snackbar).
//
// Permission denied is a normal outcome, not an error: the token
// simply stays absent, nothing crashes, and the bell button stays
// local-only. Every Firebase call here is guarded so the app
// keeps working with Firebase unavailable.

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'auth_service.dart';

/// VAPID key for Firebase Cloud Messaging web push.
///
/// Real key from the Firebase console (Project settings > Cloud
/// Messaging > Web Push certificates). It is a PUBLIC key, safe to
/// ship in client code.
const String kFcmVapidKey =
    'BDxO0595CpIMc2Bt2GM006d9GwxkKWj92m3rm9oEDU86xHiyCrSx8eE24q_PRTNYuCKVyHVVUbOy3o2_PfyPxbQ';

class FcmService extends ChangeNotifier {
  final FirebaseMessaging? _messagingOverride;
  final FirebaseFirestore? _firestoreOverride;
  final AuthService? _auth;

  String? _uid;
  String? _token;
  bool _permissionGranted = false;
  String? _lastError;
  bool _initialized = false;

  /// Completed by the onRegistered listener with the installation
  /// id when a register() call finishes. Re-created per call.
  Completer<String>? _registrationCompleter;

  StreamSubscription<dynamic>? _authSub;
  final _messageController = StreamController<RemoteMessage>.broadcast();

  /// The most recent foreground message, if any. The UI can watch
  /// this (or [foregroundMessages]) to show an in-app alert.
  final ValueNotifier<RemoteMessage?> lastMessage =
      ValueNotifier<RemoteMessage?>(null);

  FcmService({
    FirebaseMessaging? messaging,
    FirebaseFirestore? firestore,
    AuthService? auth,
  })  : _messagingOverride = messaging,
        _firestoreOverride = firestore,
        _auth = auth {
    _uid = _auth?.currentUser?.uid;
    // Ask once, after the first sign-in — never on first load.
    _authSub = _auth?.authStateChanges.listen((user) {
      _uid = user?.uid;
      if (user != null && !_initialized) {
        unawaited(init(vapidKey: kFcmVapidKey));
      } else if (user != null && _token != null) {
        // Signed in (again) with a token already held: store it
        // under this uid so a rotated token is picked up even if
        // the refresh event was missed while the app was closed.
        unawaited(_storeToken(_token!));
      }
    });
  }

  /// Foreground messages (app open): the service worker does not
  /// fire while the page is in the foreground, so the UI listens
  /// here and shows an in-app alert.
  Stream<RemoteMessage> get foregroundMessages =>
      _messageController.stream;

  /// The push target id (Firebase Installation ID in
  /// firebase_messaging 17.x — see the file doc comment), if one
  /// was obtained. Stored in fcmTokens/{uid}.token.
  String? get token => _token;

  /// True once the user has granted notification permission.
  bool get permissionGranted => _permissionGranted;

  /// Last failure, if any (permission request, token fetch, token
  /// store). A denied permission is NOT recorded here — denial is
  /// a normal outcome, not an error.
  String? get lastError => _lastError;

  /// Lazily resolved FirebaseMessaging — null when Firebase was
  /// never initialised (tests) or initialisation failed. Never
  /// throws.
  FirebaseMessaging? get _messaging {
    if (_messagingOverride != null) return _messagingOverride;
    try {
      return FirebaseMessaging.instance;
    } catch (_) {
      return null;
    }
  }

  FirebaseFirestore? get _db {
    if (_firestoreOverride != null) return _firestoreOverride;
    try {
      return FirebaseFirestore.instance;
    } catch (_) {
      return null;
    }
  }

  /// Sets up the foreground-message and registration listeners,
  /// then requests permission and registers for push. Safe to call
  /// more than once — only the first call does anything. Never
  /// throws. (The _initialized flag is set only once a messaging
  /// instance exists, so a call made before Firebase is ready
  /// can be retried later instead of silently never running.)
  Future<void> init({required String vapidKey}) async {
    if (_initialized) return;
    final messaging = _messaging;
    if (messaging == null) return;
    _initialized = true;
    try {
      // onMessage is a static stream on FirebaseMessaging;
      // onRegistered fires with the installation id whenever this
      // app instance (re-)registers — including token rotation.
      FirebaseMessaging.onMessage.listen((msg) {
        lastMessage.value = msg;
        _messageController.add(msg);
        notifyListeners();
      });
      messaging.onRegistered.listen((id) {
        _token = id;
        _registrationCompleter?.complete(id);
        _registrationCompleter = null;
        unawaited(_storeToken(id));
      });
    } catch (e) {
      _lastError = e.toString();
    }
    await requestPermissionAndStoreToken(vapidKey: vapidKey);
  }

  /// Requests notification permission and, when granted, registers
  /// for push and stores the installation id under the signed-in
  /// user. Returns true when an id was obtained (and stored, when
  /// signed in). Returns false on denial or any failure — never
  /// throws. A denied permission can only be re-granted by the
  /// user in the browser's site settings; re-asking silently
  /// stays denied, so callers should show a short hint instead
  /// of looping.
  Future<bool> requestPermissionAndStoreToken({String? vapidKey}) async {
    final messaging = _messaging;
    if (messaging == null) return false;
    try {
      final settings = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) {
        _permissionGranted = false;
        return false;
      }
      _permissionGranted = true;
      // The installation id arrives on onRegistered after
      // register() — wait for it briefly rather than assuming
      // register() returns it.
      _registrationCompleter = Completer<String>();
      await messaging.register(vapidKey: vapidKey ?? kFcmVapidKey);
      final id = await _registrationCompleter!.future.timeout(
        const Duration(seconds: 10),
        onTimeout: () => '',
      );
      if (id.isEmpty) {
        // Previously silent: a registration that never fires
        // onRegistered left no trace of why no token was stored
        // (e.g. headless browsers, where permission is denied
        // without a prompt). Record it so it is diagnosable.
        _lastError = 'FCM registration timed out (no installation id '
            'in 10s).';
        return false;
      }
      _token = id;
      if (_uid != null) await _storeToken(id);
      notifyListeners();
      return true;
    } catch (e) {
      _lastError = e.toString();
      return false;
    }
  }

  /// Binds the service to a user (e.g. after sign-in when the
  /// service was created without an [AuthService]). A held token
  /// is stored under the new uid.
  void setUser(String? uid) {
    _uid = uid;
    if (uid != null && _token != null) unawaited(_storeToken(_token!));
  }

  Future<void> _storeToken(String token) async {
    final db = _db;
    final uid = _uid;
    if (db == null || uid == null) return;
    try {
      await db.collection('fcmTokens').doc(uid).set({
        'token': token,
        'platform': _platform,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      _lastError = e.toString();
    }
  }

  String get _platform {
    if (kIsWeb) return 'web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.iOS:
        return 'ios';
      default:
        return 'web';
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _messageController.close();
    lastMessage.dispose();
    super.dispose();
  }
}
