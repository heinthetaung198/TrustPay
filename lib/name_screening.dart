// Client-side display-name screening (audit H4).
//
// Free-text names (agent application, listing agentName, chat
// senderName, account sellerName) must not impersonate the
// platform: "Admin Gary", "TrustPay Official", "Escrow
// Support" and leetspeak variants are rejected/replaced here.
// This is only a client mirror — the Firestore rules are the
// real enforcement and must apply the same reserved-word and
// length checks, because a direct-API caller skips this code.
//
// "Gary" alone is NOT reserved: it is a real person's name and
// the admin's own profile name; impersonation needs the role
// word ("Admin Gary" contains 'admin' and is caught).

/// Longest display name the client will write. Rules should cap
/// senderName/agentName/sellerName at the same length.
const int kMaxDisplayNameLength = 60;

const List<String> _reservedWords = [
  'admin',
  'administrator',
  'trustpay',
  'official',
  'escrow',
  'support',
  'moderator',
  'system',
  'staff',
  // Myanmar: အက်ဒမင် (admin), တရားဝင် (official).
  'အက်ဒမင်',
  'တရားဝင်',
];

/// Lowercases, folds common leetspeak, and strips everything
/// that is not a letter/digit (spaces, punctuation, emoji,
/// zero-width joiners) so "A d m i n", "4dm1n" and "Admin!"
/// all normalise to the same string.
String normalizeDisplayName(String name) {
  const leet = {
    '0': 'o',
    '1': 'i',
    '3': 'e',
    '4': 'a',
    '5': 's',
    '7': 't',
    '@': 'a',
    r'$': 's',
  };
  final out = StringBuffer();
  for (final ch in name.toLowerCase().split('')) {
    final folded = leet[ch] ?? ch;
    if (RegExp(r'[\p{L}\p{M}\p{N}]', unicode: true).hasMatch(folded)) {
      out.write(folded);
    }
  }
  return out.toString();
}

/// True when [name] impersonates TrustPay/Admin or carries a
/// link. Empty names are not "reserved" (callers handle empty
/// separately), but an over-long name is never acceptable.
bool isReservedDisplayName(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return false;
  if (trimmed.length > kMaxDisplayNameLength) return true;
  final lower = trimmed.toLowerCase();
  if (lower.contains('http') || lower.contains('www.')) return true;
  final normalized = normalizeDisplayName(trimmed);
  return _reservedWords.any(
    (w) => normalized.contains(normalizeDisplayName(w)),
  );
}

/// [name] trimmed and capped for writing, or [fallback] when it
/// is empty/reserved. Used where the name comes from the Google
/// profile and the user cannot edit it in-app (chat senderName,
/// account sellerName) — never block the action, just do not
/// publish an impersonating label.
String safeDisplayName(String? name, {required String fallback}) {
  final trimmed = name?.trim() ?? '';
  if (trimmed.isEmpty || isReservedDisplayName(trimmed)) return fallback;
  return trimmed;
}

/// The ONE name the client writes as agentName / sellerName /
/// chat senderName: displayName ?? email ?? [fallback], each
/// screened and capped at [kMaxDisplayNameLength]. The rules'
/// isOwnName accepts exactly the display name, the token name
/// or the own email, plus the one generic [fallback] label per
/// call site ('Agent' / 'Seller' / 'Buyer') — never a localized
/// label ('ရောင်းသူ'), a legacy typed shop name, or 'Admin
/// Gary' from a non-admin. Keep the two sides in sync.
String ownDisplayName({
  String? displayName,
  String? email,
  required String fallback,
}) {
  final name = displayName?.trim() ?? '';
  if (name.isNotEmpty && !isReservedDisplayName(name)) return name;
  final mail = email?.trim() ?? '';
  if (mail.isNotEmpty && !isReservedDisplayName(mail)) return mail;
  return fallback;
}
