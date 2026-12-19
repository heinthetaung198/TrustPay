import 'dart:convert';
import 'dart:html' as html;

import 'unread_storage.dart';

class _WebUnreadStorage implements UnreadStorage {
  static const _key = 'trustpay_last_read_v1';

  @override
  Map<String, int> loadLastRead() {
    try {
      final raw = html.window.localStorage[_key];
      if (raw == null || raw.isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return {
        for (final e in decoded.entries)
          if (e.value is num) '${e.key}': (e.value as num).toInt(),
      };
    } catch (_) {
      return {};
    }
  }

  @override
  void saveLastRead(Map<String, int> lastRead) {
    try {
      html.window.localStorage[_key] = jsonEncode(lastRead);
    } catch (_) {
      // Storage full/blocked: badges still work this session.
    }
  }
}

UnreadStorage createUnreadStorage() => _WebUnreadStorage();
