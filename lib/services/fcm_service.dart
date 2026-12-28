// TrustPay push — Firebase Cloud Messaging, web push first
// (see fcm.md). The service worker (web/firebase-messaging-sw.js)
// and the real firebaseConfig + VAPID key are wired (Phase 2,
// project monaddailynews, Blaze plan). Automated sending still needs Cloud
// Functions — see fcm.md §3; until then, test pushes come
// from the Firebase console.
//
// API NOTE — registration tokens, not FIDs (changed 2026-12-07).
// firebase_messaging 17.x (the pinned version) deprecated
// getToken()/onTokenRefresh in favour of register(vapidKey:) +
// onRegistered, which emits only the 22-char Firebase
// Installation ID (FID). The app originally stored that FID in
// fcmTokens/{uid}.token (backend-schema.md §2.6) on the strength
// of the FCM docs saying the HTTP v1 `token` field accepts an
// FID during the transition. In practice it did NOT deliver:
// two Firebase console test sends to the stored FIDs
// (2026-12-07 10:58 and 12:23) were accepted with no errors and
// nothing arrived on Gary's phone, while the service worker,
// the permission/register flow and the VAPID key were all
// verified correct. So this service now calls getToken() —
// deprecated in 17.x but still implemented in
// firebase_messaging_web 4.3.1, where it calls the JS SDK's
// getToken and returns the classic FCM registration token,
// the proven send target. The stored shape is unchanged —
// only the value's kind changes back from FID to registration
// token. If a future Firebase version removes getToken(),
// revisit register()/FID then; until then, do NOT switch back
// to the FID path without a live delivery test.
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
// (backend-schema.md §2.6). The token is the classic FCM
// registration token from getToken() (see the API NOTE above).
// A new token re-stores the token. Foreground messages arrive on [foregroundMessages] (and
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
import 'package:flutter/scheduler.dart';

import '../device_info.dart';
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
  final DeviceInfo Function() _deviceInfo;

  String? _uid;
  String? _token;
  bool _permissionGranted = false;
  String? _lastError;
  bool _initialized = false;

  StreamSubscription<dynamic>? _authSub;
  final _messageController = StreamController<RemoteMessage>.broadcast();

  /// The most recent foreground message, if any. The UI can watch
  /// this (or [foregroundMessages]) to show an in-app alert.
  final ValueNotifier<RemoteMessage?> lastMessage =
      ValueNotifier<RemoteMessage?>(null);

  /// History of received foreground messages, newest first
  /// (capped at 50). The bell button opens a screen that lists
  /// these, so a notification that arrived while the app was
  /// open — or a banner that already auto-dismissed — can still
  /// be seen. Background messages are delivered by the system
  /// tray, not this list. Appended by [recordMessage], the
  /// single ingestion point for foreground messages.
  final ValueNotifier<List<RemoteMessage>> messageHistory =
      ValueNotifier<List<RemoteMessage>>(const []);

  /// Maximum messages kept in [messageHistory].
  static const int kMaxMessageHistory = 50;

  /// Foreground notifications received this session that the
  /// user has not seen yet — drives the red badge on the
  /// AppBar bell. Incremented by [recordMessage], cleared by
  /// only by entering that order's chat (markOrderRead) —
  /// opening the notifications list or Orders tab clears
  /// nothing (Gary 2026-12-19).
  final ValueNotifier<int> unreadCount = ValueNotifier<int>(0);

  /// Session notifications already seen (identity set):
  /// unreadCount is derived from history minus these, so
  /// opening one order's chat clears only its notifications
  /// (Gary 2026-12-19: bell badge stayed after entering chat).
  final Set<RemoteMessage> _readMessages = {};

  /// Order whose escrow chat is on screen: its foreground
  /// notifications are read on arrival (no bell increment).
  String? activeOrderId;

  /// Boost thread (owner uid) whose chat is on screen: same
  /// read-on-arrival treatment as [activeOrderId].
  String? activeBoostThreadId;

  void _refreshUnread() {
    void apply() {
      final n = messageHistory.value
          .where((m) => !_readMessages.contains(m))
          .length;
      if (unreadCount.value != n) unreadCount.value = n;
    }

    // markOrderRead runs while the escrow route builds;
    // defer the bell notification past the build phase.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => apply());
    } else {
      apply();
    }
  }

  /// Marks every session notification read (bell badge → 0).
  void markAllRead() {
    _readMessages.addAll(messageHistory.value);
    _refreshUnread();
  }

  /// Marks notifications for one order read (entering its
  /// escrow chat); other orders' notifications stay unread.
  void markOrderRead(String orderId) {
    for (final m in messageHistory.value) {
      if (m.data['orderId'] == orderId &&
          m.data['type'] != 'boost_message') {
        _readMessages.add(m);
      }
    }
    _refreshUnread();
  }

  /// Marks Boost-chat notifications for one thread read
  /// (entering that chat); other notifications stay unread.
  void markBoostRead(String threadUserId) {
    for (final m in messageHistory.value) {
      if (m.data['type'] == 'boost_message' &&
          (m.data['boostUserId'] == threadUserId ||
              m.data['orderId'] == threadUserId)) {
        _readMessages.add(m);
      }
    }
    _refreshUnread();
  }

  FcmService({
    FirebaseMessaging? messaging,
    FirebaseFirestore? firestore,
    AuthService? auth,
    DeviceInfo Function()? deviceInfo,
  })  : _messagingOverride = messaging,
        _firestoreOverride = firestore,
        _auth = auth,
        _deviceInfo = deviceInfo ?? currentDeviceInfo {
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

  /// Records a received foreground message: the single ingestion
  /// point. Sets [lastMessage] (the banner listens to it),
  /// prepends to [messageHistory] (the bell screen lists it,
  /// newest first, capped at [kMaxMessageHistory]) and emits on
  /// [foregroundMessages]. Tests inject messages through this
  /// method — the same path the real onMessage listener uses.
  void recordMessage(RemoteMessage msg) {
    lastMessage.value = msg;
    final updated = <RemoteMessage>[msg, ...messageHistory.value];
    if (updated.length > kMaxMessageHistory) {
      updated.removeRange(kMaxMessageHistory, updated.length);
    }
    messageHistory.value = updated;
    // Viewing this order's chat already: read on arrival.
    if (activeOrderId != null &&
        msg.data['orderId'] == activeOrderId &&
        msg.data['type'] != 'boost_message') {
      _readMessages.add(msg);
    }
    if (activeBoostThreadId != null &&
        msg.data['type'] == 'boost_message' &&
        (msg.data['boostUserId'] == activeBoostThreadId ||
            msg.data['orderId'] == activeBoostThreadId)) {
      _readMessages.add(msg);
    }
    _refreshUnread();
    _messageController.add(msg);
    notifyListeners();
  }

  /// The FCM registration token from getToken() (see the file
  /// doc comment), if one was obtained. Stored in
  /// fcmTokens/{uid}.token.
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

  /// Sets up the foreground-message listener, then requests
  /// permission and fetches the FCM registration token. Safe to
  /// call more than once — only the first call does anything. Never
  /// throws. (The _initialized flag is set only once a messaging
  /// instance exists, so a call made before Firebase is ready
  /// can be retried later instead of silently never running.)
  Future<void> init({required String vapidKey}) async {
    if (_initialized) return;
    final messaging = _messaging;
    if (messaging == null) return;
    _initialized = true;
    updateFcmServiceWorker();
    try {
      // onMessage is a static stream on FirebaseMessaging; it
      // fires for foreground messages only (the service worker
      // handles background ones).
      FirebaseMessaging.onMessage.listen((msg) {
        recordMessage(msg);
      });
    } catch (e) {
      _lastError = e.toString();
    }
    await requestPermissionAndStoreToken(vapidKey: vapidKey);
  }

  /// Requests notification permission and, when granted, fetches
  /// the FCM registration token and stores it under the signed-in
  /// user. Returns true when a token was obtained (and stored, when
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
      // getToken() (deprecated in firebase_messaging 17.x but
      // still implemented in firebase_messaging_web 4.3.1) returns
      // the classic registration token — the proven send target.
      // The register()/onRegistered flow stored only the 22-char
      // FID, and console test sends to it never arrived
      // (2026-12-07), so the FID path is not used. A getToken that
      // returns null/empty or never resolves is recorded in
      // _lastError, same as the old registration-timeout path.
      final token = await messaging
          // ignore: deprecated_member_use
          .getToken(vapidKey: vapidKey ?? kFcmVapidKey)
          .timeout(const Duration(seconds: 10), onTimeout: () => null);
      if (token == null || token.isEmpty) {
        _lastError = 'FCM token fetch failed (no registration token '
            'in 10s).';
        return false;
      }
      _token = token;
      if (_uid != null) await _storeToken(token);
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
      final info = _deviceInfo();
      final data = {
        'token': token,
        'platform': _platform,
        'updatedAt': FieldValue.serverTimestamp(),
      };
      // Legacy single-token doc (sender still reads it) plus a
      // per-device doc, so signing in on a second phone/browser
      // no longer overwrites this device's token.
      await db.collection('fcmTokens').doc(uid).set(data);
      await db
          .collection('fcmTokens')
          .doc(uid)
          .collection('devices')
          .doc(info.deviceId)
          .set({
        ...data,
        'standalone': info.standalone,
        'userAgent': info.userAgent,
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
    messageHistory.dispose();
    unreadCount.dispose();
    super.dispose();
  }
}
