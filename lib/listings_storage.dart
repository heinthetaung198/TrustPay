import 'listings_storage_stub.dart'
    if (dart.library.html) 'listings_storage_web.dart'
    as impl;

// UNUSED — Firestore replaced this (see backend-schema.md §2.3
// and services/listings_store.dart). Kept in place (not deleted)
// because the snapshot push cannot handle deletions. Do not use:
// listings are shared via Firestore now, not per-browser storage.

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
