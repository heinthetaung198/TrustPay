// TrustPay admin queues — listing reports + order flags
// (re-audit 2026-12-20: both collections were write-only;
// detection nobody can see is useless).
//
// Backend contract (rules owned by the backend agent):
//  - reports/{id}: {reporterId, listingId, reason, createdAt,
//    expiresAt} on create; admin reads all and may update
//    ONLY {status, resolvedAt, resolvedBy} to resolve.
//    Legacy docs have no status — missing means open.
//  - orderFlags/{id}: written by the order-validation
//    function {orderId, reasons, createdAt, ...}; admin reads
//    all and may update ONLY {acknowledged, acknowledgedAt,
//    acknowledgedBy}. Legacy docs have no acknowledged flag
//    — missing means unacknowledged.
// Parsing is tolerant about the flag reason field name/shape
// (reasons list, reason/flags/issues/warnings string-or-list)
// so a function-side rename degrades to a readable card, not
// a crash or a silently empty queue.
//
// Streams sort newest-first in memory (no orderBy: legacy
// docs missing createdAt would vanish from an ordered query).
// Stream errors PROPAGATE to the UI. Writes throw.

import 'package:cloud_firestore/cloud_firestore.dart';

import '../data.dart' show parseFirestoreDate;
import 'stream_limits.dart';

/// One listing report in the admin queue.
class ListingReport {
  final String id;
  final String listingId;
  final String reporterId;
  final String reason;
  final DateTime? createdAt;

  /// 'open' (incl. legacy missing) | 'resolved'.
  final String status;
  final DateTime? resolvedAt;
  final String? resolvedBy;

  const ListingReport({
    required this.id,
    required this.listingId,
    required this.reporterId,
    this.reason = '',
    this.createdAt,
    this.status = 'open',
    this.resolvedAt,
    this.resolvedBy,
  });

  bool get isOpen => status != 'resolved';

  factory ListingReport.fromMap(Map<String, dynamic> map,
      {String? docId}) {
    String str(String key) => map[key] is String ? map[key] as String : '';
    final status = str('status');
    return ListingReport(
      id: docId ?? str('id'),
      listingId: str('listingId'),
      reporterId: str('reporterId'),
      reason: str('reason'),
      createdAt: parseFirestoreDate(map['createdAt']),
      status: status.isEmpty ? 'open' : status,
      resolvedAt: parseFirestoreDate(map['resolvedAt']),
      resolvedBy: map['resolvedBy'] is String
          ? map['resolvedBy'] as String
          : null,
    );
  }
}

/// One order-validation flag in the admin queue.
class OrderFlag {
  final String id;
  final String orderId;
  final List<String> reasons;
  final DateTime? createdAt;
  final bool acknowledged;
  final DateTime? acknowledgedAt;
  final String? acknowledgedBy;

  const OrderFlag({
    required this.id,
    required this.orderId,
    this.reasons = const [],
    this.createdAt,
    this.acknowledged = false,
    this.acknowledgedAt,
    this.acknowledgedBy,
  });

  bool get isOpen => !acknowledged;

  factory OrderFlag.fromMap(Map<String, dynamic> map, {String? docId}) {
    String str(String key) => map[key] is String ? map[key] as String : '';
    List<String> reasonsOf(Object? value) {
      if (value is List) {
        return value
            .map((e) => '$e'.trim())
            .where((e) => e.isNotEmpty)
            .toList();
      }
      if (value is String && value.trim().isNotEmpty) {
        return [value.trim()];
      }
      return const [];
    }

    var reasons = reasonsOf(map['reasons']);
    if (reasons.isEmpty) reasons = reasonsOf(map['reason']);
    if (reasons.isEmpty) reasons = reasonsOf(map['flags']);
    if (reasons.isEmpty) reasons = reasonsOf(map['issues']);
    if (reasons.isEmpty) reasons = reasonsOf(map['warnings']);
    if (reasons.isEmpty) reasons = reasonsOf(map['detail']);
    return OrderFlag(
      id: docId ?? str('id'),
      orderId: str('orderId'),
      reasons: reasons,
      createdAt: parseFirestoreDate(map['createdAt']),
      acknowledged: map['acknowledged'] == true,
      acknowledgedAt: parseFirestoreDate(map['acknowledgedAt']),
      acknowledgedBy: map['acknowledgedBy'] is String
          ? map['acknowledgedBy'] as String
          : null,
    );
  }
}

/// Interface so widget tests can inject a fake (same pattern
/// as AccountListingsService). Production:
/// [FirestoreAdminQueuesService]. Admin-only in the UI and in
/// the rules — a non-admin stream simply errors/denies.
abstract class AdminQueuesService {
  /// All reports, newest first (UI shows the open ones).
  Stream<List<ListingReport>> watchReports();

  /// All order flags, newest first (UI shows unacknowledged).
  Stream<List<OrderFlag>> watchOrderFlags();

  /// Marks a report resolved: {status:'resolved', resolvedAt,
  /// resolvedBy} — exactly the admin-update fields.
  Future<void> markReportResolved(String reportId,
      {required String adminUid});

  /// Acknowledges a flag: {acknowledged:true, acknowledgedAt,
  /// acknowledgedBy} — exactly the admin-update fields.
  Future<void> acknowledgeOrderFlag(String flagId,
      {required String adminUid});
}

class FirestoreAdminQueuesService implements AdminQueuesService {
  final FirebaseFirestore? _firestoreOverride;

  FirestoreAdminQueuesService({FirebaseFirestore? firestore})
      : _firestoreOverride = firestore;

  FirebaseFirestore? get _db {
    if (_firestoreOverride != null) return _firestoreOverride;
    try {
      return FirebaseFirestore.instance;
    } catch (_) {
      return null;
    }
  }

  static int _newestFirst(DateTime? a, DateTime? b) {
    if (a == null && b == null) return 0;
    if (a == null) return 1; // undated legacy docs last
    if (b == null) return -1;
    return b.compareTo(a);
  }

  @override
  Stream<List<ListingReport>> watchReports() {
    final db = _db;
    if (db == null) return Stream.value(const <ListingReport>[]);
    return db
        .collection('reports')
        .limit(kAdminQueueLimit)
        .snapshots()
        .map((snap) {
      final reports = snap.docs
          .map((d) {
            try {
              return ListingReport.fromMap(d.data(), docId: d.id);
            } catch (_) {
              return null; // one malformed doc must not kill the queue
            }
          })
          .whereType<ListingReport>()
          .toList()
        ..sort((a, b) => _newestFirst(a.createdAt, b.createdAt));
      return reports;
    });
  }

  @override
  Stream<List<OrderFlag>> watchOrderFlags() {
    final db = _db;
    if (db == null) return Stream.value(const <OrderFlag>[]);
    return db
        .collection('orderFlags')
        .limit(kAdminQueueLimit)
        .snapshots()
        .map((snap) {
      final flags = snap.docs
          .map((d) {
            try {
              return OrderFlag.fromMap(d.data(), docId: d.id);
            } catch (_) {
              return null;
            }
          })
          .whereType<OrderFlag>()
          .toList()
        ..sort((a, b) => _newestFirst(a.createdAt, b.createdAt));
      return flags;
    });
  }

  @override
  Future<void> markReportResolved(String reportId,
      {required String adminUid}) async {
    final db = _db;
    if (db == null) throw StateError('Firestore is not available.');
    if (reportId.isEmpty || adminUid.isEmpty) {
      throw ArgumentError('Missing report or admin.');
    }
    await db.collection('reports').doc(reportId).update({
      'status': 'resolved',
      'resolvedAt': FieldValue.serverTimestamp(),
      'resolvedBy': adminUid,
    });
  }

  @override
  Future<void> acknowledgeOrderFlag(String flagId,
      {required String adminUid}) async {
    final db = _db;
    if (db == null) throw StateError('Firestore is not available.');
    if (flagId.isEmpty || adminUid.isEmpty) {
      throw ArgumentError('Missing flag or admin.');
    }
    await db.collection('orderFlags').doc(flagId).update({
      'acknowledged': true,
      'acknowledgedAt': FieldValue.serverTimestamp(),
      'acknowledgedBy': adminUid,
    });
  }
}
