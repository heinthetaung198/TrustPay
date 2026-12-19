import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../data.dart';
import '../unread_storage.dart';
import 'chat_service.dart';

/// Unread chat-message badges (Gary 2026-12-19): the Orders
/// tab, each order card and the app icon show how many chat
/// messages from OTHER participants arrived after this user
/// last opened that order's chat — not the open-order count.
///
/// Per-order count = non-system messages with senderId != uid
/// and createdAt after the stored last-read time for
/// 'uid|orderId' (localStorage on web, see unread_storage).
/// Entering a chat marks it read; messages arriving while the
/// chat is open are read immediately.
///
/// Read cost: one capped recent-messages listener per OPEN
/// role-scoped order (ChatService.watchRecentMessages, latest
/// [ChatService.kUnreadMessageCap]); closed orders are not
/// listened to. At TrustPay's scale (a handful of open orders
/// per user) that is a few small listeners; if open orders per
/// user ever grow large, move to lastMessageAt/unread fields
/// maintained by a Cloud Function instead.
class UnreadBadges extends ChangeNotifier {
  final ChatService _chat;
  final UnreadStorage _storage;
  final DateTime Function() _now;

  UnreadBadges({
    required ChatService chat,
    UnreadStorage? storage,
    DateTime Function()? now,
  })  : _chat = chat,
        _storage = storage ?? createUnreadStorage(),
        _now = now ?? DateTime.now {
    _lastRead = _storage.loadLastRead();
  }

  late Map<String, int> _lastRead;
  String? _uid;
  String? _activeOrderId;
  final Map<String, StreamSubscription<List<ChatMessage>>> _subs = {};
  final Map<String, List<ChatMessage>> _messages = {};

  /// orderId -> unread count (only orders with count > 0).
  final ValueNotifier<Map<String, int>> counts =
      ValueNotifier<Map<String, int>>(const {});

  /// Total unread across tracked orders (tab + app icon).
  final ValueNotifier<int> total = ValueNotifier<int>(0);

  int countFor(String orderId) => counts.value[orderId] ?? 0;

  String _key(String orderId) => '${_uid ?? ''}|$orderId';

  /// Point the tracker at [uid]'s open orders (role-scoped by
  /// the caller). Listeners for orders that closed/left scope
  /// are cancelled; new orders start listening. Signed out
  /// (uid null / no orders) clears every badge.
  void setOrders(String? uid, List<Order> openOrders) {
    if (uid != _uid) {
      _uid = uid;
      _messages.clear();
    }
    final wanted = <String>{
      if (uid != null)
        for (final o in openOrders)
          if (o.id.isNotEmpty) o.id,
    };
    for (final id in _subs.keys.toList()) {
      if (!wanted.contains(id)) {
        _subs.remove(id)?.cancel();
        _messages.remove(id);
      }
    }
    for (final id in wanted) {
      if (_subs.containsKey(id)) continue;
      _subs[id] = _chat.watchRecentMessages(id).listen(
        (messages) {
          _messages[id] = messages;
          if (id == _activeOrderId) {
            _markReadInternal(id, messages);
          }
          _recompute();
        },
        onError: (Object e) =>
            debugPrint('TrustPay: unread stream error $id: $e'),
      );
    }
    _recompute();
  }

  /// The escrow chat currently on screen: its messages are
  /// read as they arrive. Pass null when leaving the chat.
  void setActiveOrder(String? orderId) {
    _activeOrderId = orderId;
    if (orderId != null) markRead(orderId);
  }

  String? get activeOrderId => _activeOrderId;

  /// Mark one order's chat read up to its latest known message
  /// (or now when none loaded yet).
  void markRead(String orderId) {
    _markReadInternal(orderId, _messages[orderId] ?? const []);
    _recompute();
  }

  void _markReadInternal(String orderId, List<ChatMessage> messages) {
    if (_uid == null || orderId.isEmpty) return;
    var latest = _now().millisecondsSinceEpoch;
    for (final m in messages) {
      final t = m.createdAt?.millisecondsSinceEpoch;
      if (t != null && t > latest) latest = t;
    }
    final key = _key(orderId);
    if ((_lastRead[key] ?? 0) >= latest) return;
    _lastRead[key] = latest;
    _storage.saveLastRead(_lastRead);
  }

  void _recompute() {
    final uid = _uid;
    final next = <String, int>{};
    var sum = 0;
    if (uid != null) {
      for (final entry in _messages.entries) {
        final since = _lastRead[_key(entry.key)] ?? 0;
        var count = 0;
        for (final m in entry.value) {
          if (m.isSystem) continue;
          if (m.senderId == null || m.senderId == uid) continue;
          final t = m.createdAt?.millisecondsSinceEpoch;
          // A just-sent message whose server timestamp has not
          // landed counts as unread (it is newer than lastRead
          // by definition) unless the chat is open.
          if (t == null || t > since) count++;
        }
        if (entry.key == _activeOrderId) count = 0;
        if (count > 0) {
          next[entry.key] = count;
          sum += count;
        }
      }
    }
    void apply() {
      if (!mapEquals(counts.value, next)) counts.value = next;
      if (total.value != sum) total.value = sum;
    }

    // Entering a chat marks read during the build phase;
    // notifying then throws setState-during-build in badge
    // builders elsewhere in the tree. Defer to post-frame.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => apply());
    } else {
      apply();
    }
  }

  @override
  void dispose() {
    for (final sub in _subs.values) {
      sub.cancel();
    }
    counts.dispose();
    total.dispose();
    super.dispose();
  }
}
