import 'listings_storage_stub.dart'
    if (dart.library.html) 'listings_storage_web.dart'
    as impl;

/// Tiny persistence layer for merchant listings.
/// Web uses localStorage; every other platform keeps memory only
/// (same code builds for mobile later — a real backend replaces this).
abstract class ListingsStorage {
  /// Returns the stored JSON string, or null if nothing was stored.
  String? load();

  /// Stores the JSON string.
  void save(String json);
}

ListingsStorage createListingsStorage() => impl.createListingsStorage();
