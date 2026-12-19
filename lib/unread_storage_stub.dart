import 'unread_storage.dart';

class _MemoryUnreadStorage implements UnreadStorage {
  Map<String, int> _data = {};
  @override
  Map<String, int> loadLastRead() => Map.of(_data);
  @override
  void saveLastRead(Map<String, int> lastRead) =>
      _data = Map.of(lastRead);
}

UnreadStorage createUnreadStorage() => _MemoryUnreadStorage();
