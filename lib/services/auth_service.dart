// TrustPay auth — Google sign-in + roles (see backend-schema.md §1).
//
// Roles live on users/{uid}.role: 'user' | 'agent-pending' |
// 'agent' | 'admin'. The ONLY admin is Gary, gated on the signed-in
// Google account's email ([kAdminEmail]) — a users/{uid}.role value
// of 'admin' alone grants nothing; the Firestore rules check the
// email. A user can never set their own role to 'agent'/'admin'
// (the rules reject it, and this service never writes those
// values — new accounts are created with role 'user').
//
// Sign-in:
//  - Web (this app's first target): Firebase Auth's own
//    signInWithPopup(GoogleAuthProvider()). google_sign_in 7.x does
//    NOT support authenticate() on web (supportsAuthenticate() is
//    false there; the web flow needs the platform-rendered button),
//    so the popup flow is the service-level sign-in on web.
//  - Android/iOS: google_sign_in 7.x — GoogleSignIn is a SINGLETON
//    and initialize() MUST be awaited exactly once before any other
//    method; then authenticate() returns an account whose
//    .authentication.idToken feeds GoogleAuthProvider.credential().
//    (Old 6.x signIn()/authentication patterns do not compile.)
//
// Graceful degradation (Firebase unavailable): Firebase is
// initialised with dummy values, so Firestore/Auth calls fail at
// runtime. Nothing here throws on construction — [currentUser] is
// null, [roleStream] emits 'user', and [signInWithGoogle] rethrows
// its failure so the UI can show an error state instead of
// crashing.

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../name_screening.dart';

/// The only admin account (Gary). The Firestore rules gate admin on
/// this exact Google email; [AuthService.isAdmin] mirrors it.
/// Gary's Firebase project owner account is "Arnold 77"
/// (arn0ld190487@gmail.com) — he signed in to Firebase with that
/// account himself. heinlaylay5454@gmail.com is only his Vercel
/// email and is NOT the admin.
const String kAdminEmail = 'arn0ld190487@gmail.com';

class AuthService extends ChangeNotifier {
  final FirebaseAuth? _authOverride;
  final FirebaseFirestore? _firestoreOverride;

  bool _googleInitialized = false;
  String _currentRole = 'user';
  bool _currentVerified = false;

  /// users/{uid}.displayName as last seen on the doc stream —
  /// the user-EDITED name (Profile edit-name, Gary 2026-12-22).
  /// Null until the doc loads, when no name is stored, or when
  /// signed out.
  String? _docDisplayName;

  /// Onboarding choice users/{uid}.intent: 'merchant' | 'user'
  /// (Gary 2026-12-30). Null = not answered yet.
  String? _intent;
  bool _intentLoaded = false;

  final _roleController = StreamController<String>.broadcast();
  StreamSubscription<User?>? _authSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _docSub;

  AuthService({FirebaseAuth? auth, FirebaseFirestore? firestore})
      : _authOverride = auth,
        _firestoreOverride = firestore {
    // Resolve the role synchronously when a session is already
    // restored (e.g. app reload): the admin email reads as
    // 'admin' immediately instead of flashing 'user' until the
    // first auth-state event arrives. (The stream below still
    // resolves it a moment later for the async-restore case.)
    _currentRole = roleFor(email: currentUser?.email, docRole: null);
    _listenToAuth();
  }

  /// Lazily resolved FirebaseAuth — null when Firebase was never
  /// initialised (unit tests) or initialisation failed. Never
  /// throws: every caller treats null as "signed out / degraded".
  FirebaseAuth? get _auth {
    if (_authOverride != null) return _authOverride;
    try {
      return FirebaseAuth.instance;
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

  User? get currentUser {
    try {
      return _auth?.currentUser;
    } catch (_) {
      return null;
    }
  }

  Stream<User?> get authStateChanges {
    try {
      final auth = _auth;
      if (auth != null) return auth.authStateChanges();
    } catch (_) {
      // Fall through to the signed-out stream below.
    }
    return Stream<User?>.value(null);
  }

  bool get isSignedIn => currentUser != null;

  /// The signed-in uid, or null when signed out. (A getter of
  /// its own so UI gates and tests do not need a firebase_auth
  /// User object, which has no public constructor.)
  String? get uid => currentUser?.uid;

  /// True only when the signed-in Google account is Gary's.
  bool get isAdmin =>
      currentUser?.email == kAdminEmail &&
      currentUser?.emailVerified == true;

  /// Emits the current role immediately, then every change:
  /// 'user' | 'agent-pending' | 'agent' | 'admin'. 'user' when
  /// signed out, when there is no user doc, or when Firestore is
  /// unreachable (Firebase unavailable).
  Stream<String> get roleStream async* {
    yield _currentRole;
    yield* _roleController.stream;
  }

  /// Last emitted role, default 'user'.
  String get currentRole => _currentRole;

  /// Admin-granted green mark (users/{uid}.verified). The
  /// admin always counts verified. Default false.
  bool get currentVerified => isAdmin || _currentVerified;

  /// The ONE display name the client shows/writes for the
  /// signed-in user: the edited users/{uid}.displayName when
  /// one is stored, else the Google profile name (which may be
  /// email-derived — exactly what edit-name lets agents fix).
  /// Every name consumer (Profile header, listing agentName,
  /// account sellerName, chat senderName, dashboard, support)
  /// reads THIS, never currentUser.displayName directly, so a
  /// rename applies everywhere at once. Callers still screen
  /// it (safeDisplayName / ownDisplayName) before publishing.
  String? get currentIntent => _intent;

  /// True once the user doc snapshot has resolved intent
  /// (answered or not) — Home must not flash the question
  /// before this, nor skip it for existing users.
  bool get intentLoaded => _intentLoaded;

  String? get currentDisplayName {
    final doc = _docDisplayName?.trim();
    if (doc != null && doc.isNotEmpty) return doc;
    return currentUser?.displayName;
  }

  static bool verifiedFor({required String? email, required Object? docVerified}) =>
      email == kAdminEmail || docVerified == true;

  /// Pure role resolution, shared by the stream and the tests:
  /// the admin email always wins over the stored role.
  static String roleFor({required String? email, required String? docRole}) {
    if (email == kAdminEmail) return 'admin';
    return docRole ?? 'user';
  }

  void _listenToAuth() {
    try {
      _authSub = authStateChanges.listen(
        _onAuthUser,
        onError: (_) => _emitRole('user'),
      );
    } catch (_) {
      _emitRole('user');
    }
  }

  void _onAuthUser(User? user) {
    _docSub?.cancel();
    _docSub = null;
    if (user == null) {
      _currentVerified = false;
      _docDisplayName = null;
      _intent = null;
      _intentLoaded = false;
      _emitRole('user');
      return;
    }
    if (user.email == kAdminEmail) _emitRole('admin');
    // First sign-in (and every app start while signed in): make
    // sure the user doc exists, then watch its role + verified
    // flag (admin too: stored role sync + green mark).
    unawaited(_ensureUserDoc(user));
    try {
      final db = _db;
      if (db == null) {
        _emitRole('user');
        return;
      }
      _docSub = db
          .collection('users')
          .doc(user.uid)
          .snapshots()
          .listen(
            (snap) {
              _currentVerified = verifiedFor(
                  email: user.email,
                  docVerified: snap.data()?['verified']);
              final docName = snap.data()?['displayName'];
              _docDisplayName = docName is String ? docName : null;
              final docIntent = snap.data()?['intent'];
              _intent = (docIntent == 'merchant' || docIntent == 'user')
                  ? docIntent as String
                  : null;
              _intentLoaded = true;
              _emitRole(roleFor(
                  email: user.email,
                  docRole: snap.data()?['role'] as String?));
              notifyListeners();
            },
            onError: (_) => _emitRole('user'),
          );
    } catch (_) {
      _emitRole('user');
    }
  }

  void _emitRole(String role) {
    if (_currentRole == role) return;
    _currentRole = role;
    _roleController.add(role);
    notifyListeners();
  }

  /// Signs in with Google. On web via Firebase Auth's popup flow;
  /// on mobile via google_sign_in 7.x (initialize once, then
  /// authenticate). On success the users/{uid} doc is created if
  /// it does not exist yet (role 'user' on create — never
  /// 'agent'; the stored role is then synced to 'admin' for the
  /// admin email, which the rules allow as an admin update).
  /// On failure the error is rethrown so the caller can show it
  /// (e.g. the dashboard sign-in button shows a snackbar).
  Future<void> signInWithGoogle() async {
    try {
      final auth = _auth;
      if (auth == null) {
        throw StateError(
            'Firebase is not initialised.');
      }
      if (kIsWeb) {
        await auth.signInWithPopup(GoogleAuthProvider());
      } else {
        final account = await _googleAuthenticate();
        final idToken = account.authentication.idToken;
        if (idToken == null) {
          throw StateError('Google sign-in returned no ID token.');
        }
        await auth.signInWithCredential(
          GoogleAuthProvider.credential(idToken: idToken),
        );
      }
      final user = auth.currentUser;
      if (user != null) {
        // Resolve the role synchronously NOW: the auth-state
        // stream delivers _onAuthUser asynchronously, and the UI
        // rebuilds on notifyListeners() below — without this the
        // Dashboard briefly showed the 'user' branch right after
        // sign-in. (_onAuthUser is idempotent, so the stream
        // delivering the same user again is a no-op.)
        _onAuthUser(user);
        await _ensureUserDoc(user);
      }
    } catch (e) {
      debugPrint('TrustPay AuthService: sign-in failed: $e');
      notifyListeners();
      rethrow;
    }
    notifyListeners();
  }

  /// google_sign_in 7.x: the singleton must be initialized (once)
  /// before authenticate() may be called. Not used on web.
  Future<GoogleSignInAccount> _googleAuthenticate() async {
    final signIn = GoogleSignIn.instance;
    if (!_googleInitialized) {
      await signIn.initialize();
      _googleInitialized = true;
    }
    return signIn.authenticate();
  }

  /// Stores the onboarding choice on users/{uid}.intent.
  /// Rules allow only 'merchant'/'user'. Rethrows on failure
  /// so the question screen can show it and stay.
  Future<void> saveIntent(String intent) async {
    if (intent != 'merchant' && intent != 'user') {
      throw ArgumentError.value(intent, 'intent');
    }
    final db = _db;
    final user = currentUser;
    if (db == null || user == null) {
      throw StateError('Not signed in.');
    }
    await db.collection('users').doc(user.uid).update({
      'intent': intent,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    _intent = intent;
    _intentLoaded = true;
    notifyListeners();
  }

  Future<void> signOut() async {
    try {
      await _auth?.signOut();
    } catch (_) {
      // Signing out of a dead backend is still a sign-out.
    }
    try {
      if (_googleInitialized) await GoogleSignIn.instance.signOut();
    } catch (_) {
      // Same: never fail sign-out on the Google side either.
    }
    _currentVerified = false;
    _docDisplayName = null;
    _intent = null;
    _intentLoaded = false;
    _emitRole('user');
    notifyListeners();
  }

  /// Creates users/{uid} on first sign-in (displayName, email,
  /// photoURL, role 'user', createdAt server timestamp). Never
  /// overwrites an existing doc, except it syncs the stored role
  /// to 'admin' for the admin email (the rules allow the admin to
  /// update their own doc, but NOT to create it with role
  /// 'admin' — hence create-as-'user' first, then the update).
  /// Never throws — a missing doc just means the role stays
  /// 'user' until Firestore is reachable.
  Future<void> _ensureUserDoc(User user) async {
    try {
      final db = _db;
      if (db == null) return;
      final ref = db.collection('users').doc(user.uid);
      final snap = await ref.get();
      if (!snap.exists) {
        // Rules bind email to the token and screen/cap
        // displayName + photoURL (H4/H3): sanitize here so a
        // reserved/over-long Google name or a non-https photo
        // cannot make the whole user-doc create fail (which
        // would strand the role at 'user' with no visible
        // error). No email = no doc; Google sign-in has one.
        final email = user.email ?? '';
        if (email.isEmpty) return;
        final displayName = user.displayName?.trim();
        final photoURL = user.photoURL;
        await ref.set({
          'displayName': (displayName == null ||
                  displayName.isEmpty ||
                  displayName.length > kMaxDisplayNameLength ||
                  (email != kAdminEmail &&
                      isReservedDisplayName(displayName)))
              ? null
              : displayName,
          'email': email,
          'photoURL': (photoURL != null &&
                  photoURL.length <= 500 &&
                  photoURL.startsWith('https://'))
              ? photoURL
              : null,
          'role': 'user',
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      // One-time heal: the admin email always reads as 'admin'
      // (roleFor), so the stored role must say so too — the
      // console showed 'user' while the app showed 'Admin'.
      // Once the doc says 'admin' the condition is false and no
      // write happens. (snap was read before the set above, so a
      // just-created doc still takes this branch — intended.)
      if (user.email == kAdminEmail && snap.data()?['role'] != 'admin') {
        await ref.update({
          'role': 'admin',
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    } catch (e) {
      debugPrint('TrustPay AuthService: could not ensure user doc: $e');
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _docSub?.cancel();
    _roleController.close();
    super.dispose();
  }
}
