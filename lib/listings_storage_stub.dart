import 'listings_storage.dart';

/// Memory-only storage (non-web platforms): listings live until the
/// app closes. A real backend replaces this when one exists.
class _MemoryStorage implements ListingsStorage {
  String? _data;

  @override
  String? load() => _data;

  @override
  void save(String json) {
    _data = json;
  }
}

ListingsStorage createListingsStorage() => _MemoryStorage();
