// TrustPay escrow chat — Firestore messages (see
// backend-schema.md §2.5).
//
// Chat document id == order id; messages live in
// chats/{orderId}/messages/{messageId}. Exactly 3 participants:
// the buyer, the agent, and Admin Gary. [senderRole] is the
// sender's role IN THIS TRADE ('buyer' | 'agent' | 'admin') and
// must match the caller's actual role — the rules check it
// against the parent order. Messages are immutable (no update,
// no delete except admin moderation). No KPay number is ever
// stored in a message; "Admin Gary will send the KPay number in
// this chat" stays a UI string.
//
// Graceful degradation: with Firebase unavailable the
// stream yields an empty list and [sendMessage] throws a
// StateError the caller catches (the escrow screen shows the
// error and keeps the typed text — it never silently falls back
// to a local-only list for a real order); nothing here crashes
// the app.

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../data.dart';
import '../name_screening.dart';
import 'stream_limits.dart';

class ChatService {
  final FirebaseFirestore? _firestoreOverride;

  ChatService({FirebaseFirestore? firestore})
      : _firestoreOverride = firestore;

  /// Null when Firebase was never initialised (tests) or
  /// initialisation failed. Never throws.
  FirebaseFirestore? get _db {
    if (_firestoreOverride != null) return _firestoreOverride;
    try {
      return FirebaseFirestore.instance;
    } catch (_) {
      return null;
    }
  }

  CollectionReference<Map<String, dynamic>>? _messages(String orderId) =>
      _db?.collection('chats').doc(orderId).collection('messages');

  /// Chat history: the LATEST [kChatMessagesLimit] messages,
  /// oldest first (queried newest-first + reversed, so the
  /// cap drops the OLDEST messages, never the recent ones a
  /// plain ascending limit would lose). Older messages are
  /// not loaded — no pagination yet (stream_limits.dart).
  /// Empty only when Firestore is unusable (never
  /// initialised); stream errors (e.g. permission-denied)
  /// propagate to the StreamBuilder's hasError — a try/catch
  /// around `yield*` would not catch them anyway, it only hid
  /// them behind an empty chat.
  Stream<List<ChatMessage>> watchMessages(String orderId) {
    final messages = _messages(orderId);
    if (messages == null) {
      return Stream.value(const <ChatMessage>[]);
    }
    return _latest(messages, kChatMessagesLimit);
  }

  Stream<List<ChatMessage>> _latest(
      CollectionReference<Map<String, dynamic>> messages, int cap) {
    return messages
        .orderBy('createdAt', descending: true)
        .limit(cap)
        .snapshots()
        .map((snap) => snap.docs
            .map((d) {
              try {
                return ChatMessage.fromMap(d.data(), docId: d.id);
              } catch (_) {
                // A malformed message must not kill the chat.
                return null;
              }
            })
            .whereType<ChatMessage>()
            .toList()
            .reversed
            .toList());
  }

  /// Cap for unread-badge listeners: only the latest messages
  /// per open order are streamed (badge shows 99+ past that).
  static const int kUnreadMessageCap = 100;

  /// Latest [kUnreadMessageCap] messages, oldest first — the
  /// unread-badge feed. Default derives from [watchMessages]
  /// (test fakes overriding that get this free); the real
  /// Firestore query below caps reads server-side.
  Stream<List<ChatMessage>> watchRecentMessages(String orderId) {
    final messages = _messages(orderId);
    if (messages == null) return watchMessages(orderId);
    return _latest(messages, kUnreadMessageCap);
  }

  /// Sends one message. [senderRole] must be the sender's role in
  /// this trade ('buyer' | 'agent' | 'admin') — the rules reject
  /// anything else. Text is 1–2000 characters (rules-enforced).
  /// [senderName] is the sender's profile name; it is capped and
  /// screened here (audit C4/H4) so a non-admin can never post
  /// under an "Admin Gary"-style label, and isSystem is ALWAYS
  /// false — client messages are never system lines. Throws when
  /// Firestore is unusable or the arguments are invalid.
  Future<void> sendMessage(
    String orderId, {
    required String senderId,
    required String senderRole,
    required String senderName,
    required String text,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Message text is empty.');
    }
    if (trimmed.length > 2000) {
      throw ArgumentError('Message is longer than 2000 characters.');
    }
    if (senderRole != 'buyer' &&
        senderRole != 'agent' &&
        senderRole != 'admin') {
      throw ArgumentError('Unknown senderRole: $senderRole');
    }
    final messages = _messages(orderId);
    if (messages == null) {
      throw StateError('Firestore is not available.');
    }
    final safeName = senderRole == 'admin'
        ? 'Admin Gary'
        : safeDisplayName(senderName,
            fallback: senderRole == 'agent' ? 'Agent' : 'Buyer');
    await messages.add({
      'senderId': senderId,
      'senderRole': senderRole,
      'senderName': safeName,
      'text': trimmed,
      'isSystem': false,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }
}
