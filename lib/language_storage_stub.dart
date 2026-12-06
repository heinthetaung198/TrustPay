import 'language_storage.dart';

/// Memory-only storage (non-web platforms and tests): the
/// language choice lives until the app closes.
class _MemoryLanguageStorage implements LanguageStorage {
  bool? _myanmar;

  @override
  bool? loadMyanmar() => _myanmar;

  @override
  void saveMyanmar(bool myanmar) {
    _myanmar = myanmar;
  }
}

LanguageStorage createLanguageStorage() => _MemoryLanguageStorage();
