// TrustPay Telegram notifications — client link flow.
//
// PWA push proved unreliable for sound / screen-off delivery
// on Gary's Xiaomi (2026-12-16) despite correct settings, so
// order/chat alerts ALSO go to Telegram, whose native app
// rings reliably. The user links once from Profile:
//   1. App creates telegramLinkCodes/{code} {uid, expiresAt,
//      used:false} — one-time, 15-minute expiry (rules: a
//      signed-in user may create only their own code).
//   2. App opens https://t.me/<bot>?start=<code>.
//   3. The telegramWebhook Cloud Function verifies the code
//      and writes telegramLinks/{uid} {chatId, username,
//      linkedAt} with the Admin SDK (clients can never write
//      it; the owner may read it and delete it to disconnect).
// The bot token never reaches the client.

import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

/// PLACEHOLDER — must be replaced with the real bot username
/// Gary creates via @BotFather before go-live. The connect
/// link is built from this constant only.
const String kTelegramBotUsername = 'trustpay_noti_bot';

class TelegramLink {
  final String? username;
  const TelegramLink({this.username});
}

abstract class TelegramService {
  /// Live link state for [uid]: null while not connected.
  Stream<TelegramLink?> watchLink(String uid);

  /// Creates a one-time link code for [uid] and returns it.
  /// Throws on failure (the UI shows it — no silent failure).
  Future<String> createLinkCode(String uid);

  /// Disconnects: deletes telegramLinks/{uid}.
  Future<void> disconnect(String uid);

  String connectUrl(String code) =>
      'https://t.me/$kTelegramBotUsername?start=$code';
}

class FirestoreTelegramService implements TelegramService {
  final FirebaseFirestore? _firestoreOverride;

  FirestoreTelegramService({FirebaseFirestore? firestore})
      : _firestoreOverride = firestore;

  FirebaseFirestore? get _db {
    if (_firestoreOverride != null) return _firestoreOverride;
    try {
      return FirebaseFirestore.instance;
    } catch (_) {
      return null;
    }
  }

  @override
  String connectUrl(String code) =>
      'https://t.me/$kTelegramBotUsername?start=$code';

  @override
  Stream<TelegramLink?> watchLink(String uid) {
    final db = _db;
    if (db == null) return Stream.value(null);
    return db.collection('telegramLinks').doc(uid).snapshots().map(
          (snap) => snap.exists
              ? TelegramLink(username: snap.data()?['username'] as String?)
              : null,
        );
  }

  @override
  Future<String> createLinkCode(String uid) async {
    final db = _db;
    if (db == null) throw StateError('Firestore is not available.');
    // Telegram /start payloads allow A-Za-z0-9_- (max 64).
    const alphabet =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
    final rng = Random.secure();
    final code =
        List.generate(24, (_) => alphabet[rng.nextInt(alphabet.length)])
            .join();
    // createdAt is a server timestamp (audit H1). expiresAt
    // cannot be serverTimestamp()+15min from the client, so it
    // stays client-computed for display/back-compat only: the
    // rules bound it to (request.time, request.time + 20min)
    // and the webhook derives the real expiry from the
    // server-stamped createdAt + 15min, never trusting it.
    final now = DateTime.now();
    await db.collection('telegramLinkCodes').doc(code).set({
      'uid': uid,
      'used': false,
      'createdAt': FieldValue.serverTimestamp(),
      'expiresAt': Timestamp.fromDate(now.add(const Duration(minutes: 15))),
    });
    return code;
  }

  @override
  Future<void> disconnect(String uid) async {
    final db = _db;
    if (db == null) throw StateError('Firestore is not available.');
    await db.collection('telegramLinks').doc(uid).delete();
  }
}
