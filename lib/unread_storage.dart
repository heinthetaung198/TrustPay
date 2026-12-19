import 'unread_storage_stub.dart'
    if (dart.library.html) 'unread_storage_web.dart' as impl;

/// Persistence for per-order chat last-read timestamps
/// (unread badges, Gary 2026-12-19). Web uses localStorage;
/// other platforms keep memory only for now (same conditional
/// pattern as language_storage). Keys are 'uid|orderId',
/// values epoch milliseconds.
abstract class UnreadStorage {
  Map<String, int> loadLastRead();
  void saveLastRead(Map<String, int> lastRead);
}

UnreadStorage createUnreadStorage() => impl.createUnreadStorage();
