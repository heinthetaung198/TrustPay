import 'dart:html' as html;

import 'listings_storage.dart';

/// Web storage: listings persist in the browser's localStorage,
/// so a merchant's listing survives a page reload.
class _WebStorage implements ListingsStorage {
  static const _key = 'trustpay_listings_v1';

  @override
  String? load() => html.window.localStorage[_key];

  @override
  void save(String json) {
    html.window.localStorage[_key] = json;
  }
}

ListingsStorage createListingsStorage() => _WebStorage();
