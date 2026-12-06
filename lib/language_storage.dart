import 'language_storage_stub.dart'
    if (dart.library.html) 'language_storage_web.dart'
    as impl;

/// Tiny persistence layer for the language choice (English /
/// Myanmar toggle in the header). Web uses localStorage, so the
/// choice survives a page reload; every other platform keeps
/// memory only (same code builds for mobile later).
abstract class LanguageStorage {
  /// Returns true for Myanmar, false for English, or null when
  /// nothing was stored yet.
  bool? loadMyanmar();

  /// Stores the choice.
  void saveMyanmar(bool myanmar);
}

LanguageStorage createLanguageStorage() => impl.createLanguageStorage();
