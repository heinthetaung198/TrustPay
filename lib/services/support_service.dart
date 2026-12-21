// TrustPay support form (Gary 2026-12-21): signed-in users
// message the Admin Team; admin reads/resolves in Admin Panel.
// supportMessages/{id}: {userId, userName, userEmail, category,
// message, status:'open', createdAt, expiresAt} on create;
// admin update ONLY {status, resolvedAt, resolvedBy, updatedAt}.
// Rules enforce own-create, caps, server time, no public read.

import 'package:cloud_firestore/cloud_firestore.dart';

import '../data.dart' show parseFirestoreDate;
import 'stream_limits.dart';

const kSupportCategories = [
  'general',
  'order',
  'payment',
  'account',
  'agent',
  'other',
];

class SupportMessage {
  final String id;
  final String userId;
  final String userName;
  final String userEmail;
  final String category;
  final String message;
  final String status;
  final DateTime? createdAt;
  const SupportMessage({
    required this.id,
    required this.userId,
    this.userName = '',
    this.userEmail = '',
    this.category = 'general',
    this.message = '',
    this.status = 'open',
    this.createdAt,
  });
  bool get isOpen => status != 'resolved';
  factory SupportMessage.fromMap(Map<String, dynamic> map, {String? docId}) {
    String str(String k) => map[k] is String ? map[k] as String : '';
    final status = str('status');
    return SupportMessage(
      id: docId ?? str('id'),
      userId: str('userId'),
      userName: str('userName'),
      userEmail: str('userEmail'),
      category: str('category').isEmpty ? 'general' : str('category'),
      message: str('message'),
      status: status.isEmpty ? 'open' : status,
      createdAt: parseFirestoreDate(map['createdAt']),
    );
  }
}

abstract class SupportService {
  Future<void> submit({
    required String userId,
    required String userName,
    required String userEmail,
    required String category,
    required String message,
  });
  Stream<List<SupportMessage>> watchMine(String userId);
  Stream<List<SupportMessage>> watchAll();
  Future<void> markResolved(String id, {required String adminUid});
}

class FirestoreSupportService implements SupportService {
  final FirebaseFirestore? _override;
  FirestoreSupportService({FirebaseFirestore? firestore})
    : _override = firestore;
  FirebaseFirestore? get _db {
    if (_override != null) return _override;
    try {
      return FirebaseFirestore.instance;
    } catch (_) {
      return null;
    }
  }

  static List<SupportMessage> _sorted(
    QuerySnapshot<Map<String, dynamic>> snap,
  ) {
    final list =
        snap.docs
            .map((d) {
              try {
                return SupportMessage.fromMap(d.data(), docId: d.id);
              } catch (_) {
                return null;
              }
            })
            .whereType<SupportMessage>()
            .toList()
          ..sort((a, b) {
            if (a.createdAt == null && b.createdAt == null) return 0;
            if (a.createdAt == null) return 1;
            if (b.createdAt == null) return -1;
            return b.createdAt!.compareTo(a.createdAt!);
          });
    return list;
  }

  @override
  Future<void> submit({
    required String userId,
    required String userName,
    required String userEmail,
    required String category,
    required String message,
  }) async {
    final db = _db;
    if (db == null) throw StateError('Firestore is not available.');
    final text = message.trim();
    if (userId.isEmpty || text.length < 3 || text.length > 2000) {
      throw ArgumentError('Invalid support message.');
    }
    await db.collection('supportMessages').add({
      'userId': userId,
      'userName': userName.trim().substring(
        0,
        userName.trim().length > 80 ? 80 : userName.trim().length,
      ),
      'userEmail': userEmail.trim(),
      'category': kSupportCategories.contains(category) ? category : 'general',
      'message': text,
      'status': 'open',
      'createdAt': FieldValue.serverTimestamp(),
      // ~180d TTL bound (rules window 90-200d).
      'expiresAt': Timestamp.fromDate(
        DateTime.now().add(const Duration(days: 180)),
      ),
    });
  }

  @override
  Stream<List<SupportMessage>> watchMine(String userId) {
    final db = _db;
    if (db == null || userId.isEmpty) {
      return Stream.value(const <SupportMessage>[]);
    }
    return db
        .collection('supportMessages')
        .where('userId', isEqualTo: userId)
        .limit(kSupportMessagesLimit)
        .snapshots()
        .map(_sorted);
  }

  @override
  Stream<List<SupportMessage>> watchAll() {
    final db = _db;
    if (db == null) return Stream.value(const <SupportMessage>[]);
    return db
        .collection('supportMessages')
        .limit(kAdminQueueLimit)
        .snapshots()
        .map(_sorted);
  }

  @override
  Future<void> markResolved(String id, {required String adminUid}) async {
    final db = _db;
    if (db == null) throw StateError('Firestore is not available.');
    if (id.isEmpty || adminUid.isEmpty) {
      throw ArgumentError('Missing support message or admin.');
    }
    await db.collection('supportMessages').doc(id).update({
      'status': 'resolved',
      'resolvedAt': FieldValue.serverTimestamp(),
      'resolvedBy': adminUid,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }
}
