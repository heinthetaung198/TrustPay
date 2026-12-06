import 'dart:html' as html;

import 'language_storage.dart';

/// Web storage: the language choice persists in the browser's
/// localStorage, so a reload restores Myanmar instead of
/// resetting to English.
class _WebLanguageStorage implements LanguageStorage {
  static const _key = 'trustpay_language_v1';

  @override
  bool? loadMyanmar() {
    final stored = html.window.localStorage[_key];
    if (stored == 'my') return true;
    if (stored == 'en') return false;
    return null;
  }

  @override
  void saveMyanmar(bool myanmar) {
    html.window.localStorage[_key] = myanmar ? 'my' : 'en';
  }
}

LanguageStorage createLanguageStorage() => _WebLanguageStorage();
