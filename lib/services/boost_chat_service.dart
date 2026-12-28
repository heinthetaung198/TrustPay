// TrustPay Boost Admin chat (Gary 2026-12-28).
//
// One persistent thread per signed-in user:
//   boostChats/{uid}
//     {userId, userName, userEmail, userRole,
//      lastMessageId, lastMessageText, lastSenderId,
//      lastSenderRole, lastMessageAt,
//      userUnreadCount, adminUnreadCount,
//      createdAt, updatedAt}
//   boostChats/{uid}/messages/{messageId}
//     {senderId, senderRole: 'user'|'admin', senderName,
//      text, createdAt}
//
// The thread document is created by the FIRST message, in the
// same Firestore transaction as that message. Every later send
// also updates the thread summary + unread counters in the same
// transaction. Firestore rules bind the two writes together
// (the thread's lastMessageId must point at the message being
// created), so a direct-API client cannot create a hidden
// message, fake the Admin Panel preview, or move the other
// side's unread counter by itself.
//
// No Boost price/payment state lives here: price and payment are
// agreed with Admin in the chat, exactly as Gary decided.

import 'package:cloud_firestore/cloud_firestore.dart';

import '../data.dart' show formatChatTime, parseFirestoreDate;
import '../name_screening.dart';
import 'stream_limits.dart';

const int kBoostChatMaxTextLength = 2000;
const int kBoostChatMaxUnread = 9999;

class BoostChatThread {
  final String userId;
  final String userName;
  final String userEmail;
  final String userRole;
  final String lastMessageId;
  final String lastMessageText;
  final String lastSenderId;
  final String lastSenderRole;
  final DateTime? lastMessageAt;
  final int userUnreadCount;
  final int adminUnreadCount;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const BoostChatThread({
    required this.userId,
    this.userName = '',
    this.userEmail = '',
    this.userRole = 'user',
    this.lastMessageId = '',
    this.lastMessageText = '',
    this.lastSenderId = '',
    this.lastSenderRole = '',
    this.lastMessageAt,
    this.userUnreadCount = 0,
    this.adminUnreadCount = 0,
    this.createdAt,
    this.updatedAt,
  });

  factory BoostChatThread.fromMap(
    Map<String, dynamic> map, {
    required String docId,
  }) {
    String str(String key) => map[key] is String ? map[key] as String : '';
    int count(String key) {
      final value = map[key];
      if (value is int) return value < 0 ? 0 : value;
      if (value is num && value.isFinite) {
        final n = value.toInt();
        return n < 0 ? 0 : n;
      }
      return 0;
    }

    final role = str('userRole');
    return BoostChatThread(
      userId: docId,
      userName: str('userName'),
      userEmail: str('userEmail'),
      userRole: role.isEmpty ? 'user' : role,
      lastMessageId: str('lastMessageId'),
      lastMessageText: str('lastMessageText'),
      lastSenderId: str('lastSenderId'),
      lastSenderRole: str('lastSenderRole'),
      lastMessageAt: parseFirestoreDate(map['lastMessageAt']),
      userUnreadCount: count('userUnreadCount'),
      adminUnreadCount: count('adminUnreadCount'),
      createdAt: parseFirestoreDate(map['createdAt']),
      updatedAt: parseFirestoreDate(map['updatedAt']),
    );
  }
}

class BoostChatMessage {
  final String id;
  final String senderId;
  final String senderRole; // 'user' | 'admin'
  final String senderName;
  final String text;
  final DateTime? createdAt;

  const BoostChatMessage({
    required this.id,
    required this.senderId,
    required this.senderRole,
    this.senderName = '',
    required this.text,
    this.createdAt,
  });

  bool get isAdmin => senderRole == 'admin';
  String get time =>
      createdAt == null ? '' : formatChatTime(createdAt!.toLocal());

  factory BoostChatMessage.fromMap(
    Map<String, dynamic> map, {
    required String docId,
  }) {
    String str(String key) => map[key] is String ? map[key] as String : '';
    return BoostChatMessage(
      id: docId,
      senderId: str('senderId'),
      senderRole: str('senderRole'),
      senderName: str('senderName'),
      text: str('text'),
      createdAt: parseFirestoreDate(map['createdAt']),
    );
  }
}

abstract class BoostChatService {
  /// The signed-in user's own thread, or null before the first
  /// message creates it. Errors propagate so the UI can show
  /// them instead of pretending there are no messages.
  Stream<BoostChatThread?> watchThread(String userId);

  /// Admin only in the rules: every Boost thread, newest first.
  Stream<List<BoostChatThread>> watchAllThreads();

  /// Latest messages in one thread, oldest first for display.
  Stream<List<BoostChatMessage>> watchMessages(String userId);

  /// Send as the thread owner ([isAdminSender] false; then
  /// [senderId] must equal [threadUserId]) or as Admin replying
  /// to that user's thread. [senderEmail]/[senderAccountRole]
  /// are the OWNER's identity snapshot and are only used when
  /// the owner sends; an Admin reply never rewrites them.
  Future<void> sendMessage({
    required String threadUserId,
    required String senderId,
    required String senderName,
    required String senderEmail,
    required String senderAccountRole,
    required bool isAdminSender,
    required String text,
  });

  /// Clear only the caller's side of the unread counter.
  Future<void> markRead({required String threadUserId, required bool isAdmin});
}

class FirestoreBoostChatService implements BoostChatService {
  final FirebaseFirestore? _override;

  FirestoreBoostChatService({FirebaseFirestore? firestore})
    : _override = firestore;

  FirebaseFirestore? get _db {
    if (_override != null) return _override;
    try {
      return FirebaseFirestore.instance;
    } catch (_) {
      return null;
    }
  }

  FirebaseFirestore _requireDb() {
    final db = _db;
    if (db == null) throw StateError('Firestore is not available.');
    return db;
  }

  @override
  Stream<BoostChatThread?> watchThread(String userId) {
    final db = _db;
    if (db == null || userId.isEmpty) {
      return Stream.value(null);
    }
    return db.collection('boostChats').doc(userId).snapshots().map((snap) {
      final data = snap.data();
      if (!snap.exists || data == null) return null;
      return BoostChatThread.fromMap(data, docId: snap.id);
    });
  }

  @override
  Stream<List<BoostChatThread>> watchAllThreads() {
    final db = _db;
    if (db == null) return Stream.value(const <BoostChatThread>[]);
    return db
        .collection('boostChats')
        .orderBy('lastMessageAt', descending: true)
        .limit(kBoostChatsLimit)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((d) => BoostChatThread.fromMap(d.data(), docId: d.id))
              .toList(),
        );
  }

  @override
  Stream<List<BoostChatMessage>> watchMessages(String userId) {
    final db = _db;
    if (db == null || userId.isEmpty) {
      return Stream.value(const <BoostChatMessage>[]);
    }
    return db
        .collection('boostChats')
        .doc(userId)
        .collection('messages')
        .orderBy('createdAt', descending: true)
        .limit(kBoostChatMessagesLimit)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((d) => BoostChatMessage.fromMap(d.data(), docId: d.id))
              .toList()
              .reversed
              .toList(),
        );
  }

  @override
  Future<void> sendMessage({
    required String threadUserId,
    required String senderId,
    required String senderName,
    required String senderEmail,
    required String senderAccountRole,
    required bool isAdminSender,
    required String text,
  }) async {
    final trimmed = text.trim();
    if (threadUserId.isEmpty || senderId.isEmpty) {
      throw ArgumentError('Missing Boost chat user.');
    }
    if (!isAdminSender && senderId != threadUserId) {
      throw ArgumentError('Only the thread owner or Admin can send.');
    }
    if (trimmed.isEmpty || trimmed.length > kBoostChatMaxTextLength) {
      throw ArgumentError('Invalid Boost chat message.');
    }
    if (!isAdminSender && senderEmail.trim().isEmpty) {
      throw ArgumentError('Missing sender email.');
    }

    final db = _requireDb();
    final threadRef = db.collection('boostChats').doc(threadUserId);
    final messageRef = threadRef.collection('messages').doc();
    final senderRole = isAdminSender ? 'admin' : 'user';
    final safeName = isAdminSender
        ? 'Admin'
        : ownDisplayName(displayName: senderName, fallback: 'User');
    final accountRole =
        const {
          'user',
          'agent-pending',
          'agent',
          'admin',
        }.contains(senderAccountRole)
        ? senderAccountRole
        : 'user';

    await db.runTransaction((tx) async {
      final snap = await tx.get(threadRef);
      final old = snap.data();
      int oldCount(String key) {
        final value = old?[key];
        if (value is int && value > 0) return value;
        if (value is num && value.isFinite && value > 0) {
          return value.toInt();
        }
        return 0;
      }

      int bumped(int value) =>
          value >= kBoostChatMaxUnread ? kBoostChatMaxUnread : value + 1;

      final isOwnAdminThread = isAdminSender && senderId == threadUserId;
      final userUnread = isAdminSender
          ? (isOwnAdminThread ? 0 : bumped(oldCount('userUnreadCount')))
          : 0;
      final adminUnread = isAdminSender
          ? 0
          : bumped(oldCount('adminUnreadCount'));

      final summary = <String, dynamic>{
        'lastMessageId': messageRef.id,
        'lastMessageText': trimmed,
        'lastSenderId': senderId,
        'lastSenderRole': senderRole,
        'lastMessageAt': FieldValue.serverTimestamp(),
        'userUnreadCount': userUnread,
        'adminUnreadCount': adminUnread,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      if (!snap.exists) {
        // Only the owner can create their thread (rules enforce
        // the same); Admin replies to an existing thread.
        if (senderId != threadUserId) {
          throw StateError('Boost chat does not exist yet.');
        }
        tx.set(threadRef, {
          'userId': threadUserId,
          'userName': isAdminSender ? 'Admin' : safeName,
          'userEmail': senderEmail.trim(),
          'userRole': isAdminSender ? 'admin' : accountRole,
          ...summary,
          'createdAt': FieldValue.serverTimestamp(),
        });
      } else if (isAdminSender) {
        // Identity snapshot stays exactly as the owner wrote it.
        tx.update(threadRef, summary);
      } else {
        // Owner send refreshes their own name/role snapshot;
        // email is pinned by the rules and never rewritten.
        tx.update(threadRef, {
          'userName': safeName,
          'userRole': accountRole,
          ...summary,
        });
      }

      tx.set(messageRef, {
        'senderId': senderId,
        'senderRole': senderRole,
        'senderName': safeName,
        'text': trimmed,
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
  }

  @override
  Future<void> markRead({
    required String threadUserId,
    required bool isAdmin,
  }) async {
    if (threadUserId.isEmpty) {
      throw ArgumentError('Missing Boost chat user.');
    }
    final db = _requireDb();
    final ref = db.collection('boostChats').doc(threadUserId);
    final field = isAdmin ? 'adminUnreadCount' : 'userUnreadCount';
    await db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists) return;
      final value = snap.data()?[field];
      if (value is num && value == 0) return;
      tx.update(ref, {field: 0});
    });
  }
}
