import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'data.dart';
import 'listings_storage.dart';

/// Holds the merchant listings posted in this app, with persistence
/// (localStorage on web, memory-only on other platforms — see
/// listings_storage.dart). Newest first.
class ListingsStore extends ChangeNotifier {
  final ListingsStorage _storage;
  final List<Listing> _listings = [];

  List<Listing> get listings => List.unmodifiable(_listings);

  ListingsStore({ListingsStorage? storage})
      : _storage = storage ?? createListingsStorage() {
    _load();
  }

  void _load() {
    try {
      final raw = _storage.load();
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw) as List<dynamic>;
      _listings.clear();
      for (final e in decoded) {
        try {
          _listings.add(Listing.fromJson(e as Map<String, dynamic>));
        } catch (_) {
          // An old margin-only listing (no buy/sell prices) is
          // dropped silently; the rest still load.
        }
      }
      // Newest first, in case the stored order ever differs.
      _listings.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    } catch (_) {
      // A corrupt stored file must never break startup — start empty.
      _listings.clear();
    }
  }

  void addListing(Listing listing) {
    _listings.insert(0, listing);
    _save();
    notifyListeners();
  }

  void _save() {
    try {
      _storage.save(
          jsonEncode(_listings.map((l) => l.toJson()).toList()));
    } catch (_) {
      // Persistence is a convenience; the in-memory list still works.
    }
  }
}
