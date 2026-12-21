// Client-side display-name screening (audit H4, re-audit
// 2026-12-20 lookalikes + email-as-name).
//
// Free-text names (agent application, listing agentName, chat
// senderName, account sellerName) must not impersonate the
// platform: "Admin Gary", "TrustPay Official", "Escrow
// Support", lookalike spellings (Cyrillic Аdmin, Greek
// ΤrustPay, Adm1n, Trust-Pay, fullwidth Ａdmin) and
// email-shaped names are rejected/replaced here. An email is
// NEVER a public display name — it leaks the address to every
// viewer and its local-part can itself impersonate
// ("admin.gary@…").
//
// This is only a client mirror — the Firestore rules are the
// real enforcement and must apply the same checks, because a
// direct-API caller skips this code. The backend agent owns
// that side; keep the reserved set in sync.
//
// "Gary" alone IS reserved now (re-audit): in a three-person
// escrow chat a seller/agent calling themselves just "Gary"
// reads as Admin Gary. The real admin's profile name is not
// "Gary", and admin-written names are exempt at the call
// sites that need it (chat stamps the 'Admin Gary' literal
// itself; listing validation exempts the admin).

/// Longest display name the client will write.
const int kMaxDisplayNameLength = 60;

/// Bounds for a user-EDITED display name (Profile edit-name,
/// Gary 2026-12-22: agents show an email-derived Google name
/// and must be able to change it). Tighter than
/// [kMaxDisplayNameLength] so Marketplace rows stay compact;
/// the rules cap users.displayName at 80 + screen it, so this
/// client bound is the stricter side.
const int kMinEditedDisplayNameLength = 2;
const int kMaxEditedDisplayNameLength = 40;

/// Why an edited display name was rejected (null = accepted).
enum DisplayNameError { tooShort, tooLong, reserved }

/// The name as it will be stored: trimmed, internal whitespace
/// runs (spaces, tabs, newlines) collapsed to single spaces.
String normalizeEditedDisplayName(String raw) =>
    raw.trim().replaceAll(RegExp(r'\s+'), ' ');

/// Validates a user-edited display name: 2-40 chars after
/// [normalizeEditedDisplayName], plus the reserved /
/// impersonation screen above (Admin/TrustPay/Official/Gary/
/// KPay lookalikes, email-shaped names, links, bidi controls).
/// Applies to everyone including the admin — chat already
/// stamps the 'Admin Gary' literal itself, so no profile name
/// needs a reserved word.
DisplayNameError? validateEditedDisplayName(String raw) {
  final name = normalizeEditedDisplayName(raw);
  if (name.length < kMinEditedDisplayNameLength) {
    return DisplayNameError.tooShort;
  }
  if (name.length > kMaxEditedDisplayNameLength) {
    return DisplayNameError.tooLong;
  }
  if (isReservedDisplayName(name)) return DisplayNameError.reserved;
  return null;
}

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
  'gary',
  'helpdesk',
  'customerservice',
  'customercare',
  // Payment-brand impersonation (fake KPay numbers are the
  // money-loss vector in escrow chat).
  'kpay',
  'kbzpay',
  // Myanmar: အက်ဒမင် / အက်မင် (admin), တရားဝင် (official).
  'အက်ဒမင်',
  'အက်မင်',
  'တရားဝင်',
];

/// Confusable fold: Cyrillic/Greek homoglyphs, accented Latin
/// and leetspeak, all to plain a-z. Applied after lowercasing,
/// so only lowercase keys are needed. Ambiguous leet picks
/// the impersonation-relevant reading (1 -> i for Adm1n,
/// 7 -> t for 7rustPay, 5 -> s, 4 -> a, 0 -> o, 3 -> e).
const Map<String, String> _fold = {
  // Leetspeak / symbol lookalikes.
  '0': 'o', '1': 'i', '2': 'z', '3': 'e', '4': 'a', '5': 's',
  '6': 'g', '7': 't', '8': 'b', '9': 'g',
  '@': 'a', r'$': 's', '!': 'i', '|': 'i', '+': 't',
  '€': 'e', '£': 'l', '¥': 'y', '¢': 'c',
  // Cyrillic homoglyphs.
  'а': 'a', 'б': 'b', 'в': 'b', 'г': 'r', 'д': 'd', 'е': 'e',
  'ё': 'e', 'з': 'e', 'и': 'u', 'й': 'u', 'к': 'k', 'л': 'n',
  'м': 'm', 'н': 'h', 'о': 'o', 'п': 'n', 'р': 'p', 'с': 'c',
  'т': 't', 'у': 'y', 'ф': 'o', 'х': 'x', 'ц': 'u', 'ч': 'a',
  'ш': 'w', 'щ': 'w', 'ъ': 'b', 'ы': 'b', 'ь': 'b', 'э': 'e',
  'ю': 'io', 'я': 'r', 'ѕ': 's', 'і': 'i', 'ї': 'i', 'ј': 'j',
  'һ': 'h', 'ԁ': 'd', 'ԝ': 'w', 'ԛ': 'q',
  // Greek homoglyphs.
  'α': 'a', 'β': 'b', 'γ': 'y', 'δ': 'd', 'ε': 'e', 'ζ': 'z',
  'η': 'n', 'θ': 'o', 'ι': 'i', 'κ': 'k', 'λ': 'l', 'μ': 'u',
  'ν': 'v', 'ξ': 'x', 'ο': 'o', 'π': 'n', 'ρ': 'p', 'σ': 's',
  'ς': 's', 'τ': 't', 'υ': 'u', 'φ': 'o', 'χ': 'x', 'ψ': 'y',
  'ω': 'w', 'ϲ': 'c', 'ϳ': 'j',
  // Accented / special Latin.
  'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a',
  'ā': 'a', 'ă': 'a', 'ą': 'a', 'æ': 'ae',
  'ç': 'c', 'ć': 'c', 'č': 'c',
  'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e', 'ę': 'e',
  'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ī': 'i', 'ı': 'i',
  'ñ': 'n', 'ń': 'n',
  'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'ø': 'o',
  'ō': 'o', 'œ': 'oe',
  'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ū': 'u',
  'ý': 'y', 'ÿ': 'y',
  'ß': 'ss', 'đ': 'd', 'ł': 'l', 'þ': 'p', 'ş': 's', 'ș': 's',
  'ţ': 't', 'ț': 't', 'ğ': 'g', 'ƒ': 'f',
  // Small-capital letters (NFKC does NOT fold these, and
  // Dart has no NFKC): ᴀᴅᴍɪɴ must read as admin.
  'ᴀ': 'a', 'ᴄ': 'c', 'ᴅ': 'd', 'ᴇ': 'e', 'ᴊ': 'j', 'ᴋ': 'k',
  'ᴍ': 'm', 'ᴏ': 'o', 'ᴘ': 'p', 'ᴛ': 't', 'ᴜ': 'u', 'ᴠ': 'v',
  'ᴡ': 'w', 'ᴢ': 'z', 'ɪ': 'i', 'ɴ': 'n', 'ʙ': 'b', 'ʀ': 'r',
  'ʏ': 'y', 'ɢ': 'g', 'ʜ': 'h', 'ʟ': 'l', 'ꜰ': 'f', 'ꜱ': 's',
  // Modifier / superscript / subscript letters: ᵃᵈᵐⁱⁿ, ₐdₘᵢₙ.
  'ᵃ': 'a', 'ᵇ': 'b', 'ᶜ': 'c', 'ᵈ': 'd', 'ᵉ': 'e', 'ᶠ': 'f',
  'ᵍ': 'g', 'ʰ': 'h', 'ⁱ': 'i', 'ʲ': 'j', 'ᵏ': 'k', 'ˡ': 'l',
  'ᵐ': 'm', 'ⁿ': 'n', 'ᵒ': 'o', 'ᵖ': 'p', 'ʳ': 'r', 'ˢ': 's',
  'ᵗ': 't', 'ᵘ': 'u', 'ᵛ': 'v', 'ʷ': 'w', 'ˣ': 'x', 'ʸ': 'y',
  'ᶻ': 'z', 'ₐ': 'a', 'ₑ': 'e', 'ₕ': 'h', 'ᵢ': 'i', 'ⱼ': 'j',
  'ₖ': 'k', 'ₗ': 'l', 'ₘ': 'm', 'ₙ': 'n', 'ₒ': 'o', 'ₚ': 'p',
  'ᵣ': 'r', 'ₛ': 's', 'ₜ': 't', 'ᵤ': 'u', 'ᵥ': 'v', 'ₓ': 'x',
  // Armenian lookalikes: օfficial.
  'օ': 'o', 'ս': 'u', 'ո': 'n', 'ց': 'g', 'ր': 'r', 'հ': 'h',
  'տ': 't', 'մ': 'm', 'ա': 'a', 'ե': 'e', 'կ': 'k', 'պ': 'p',
  // Letterlike symbols: ℯ ℊ ℓ ℴ ℝ.
  'ɑ': 'a', 'ɐ': 'a', 'ɒ': 'o', 'ə': 'e', 'ɘ': 'e',
  'Ꭺ': 'a', 'ᏸ': 'y', 'Ꭰ': 'd', 'Ꭼ': 'e', 'Ꮋ': 'h', 'Ꮐ': 'g',
  'ℯ': 'e', 'ℊ': 'g', 'ℓ': 'l', 'ℴ': 'o', 'ℝ': 'r', 'ℂ': 'c',
  'ℍ': 'h', 'ℕ': 'n', 'ℙ': 'p', 'ℚ': 'q', 'ℤ': 'z',
};

final RegExp _keep = RegExp(r'[\p{L}\p{M}\p{N}]', unicode: true);

/// Start code points of the mathematical alphanumeric
/// capital/small blocks (bold, italic, script, fraktur,
/// double-struck, sans, monospace...). A few letters in
/// these blocks are holes filled by letterlike symbols
/// (ℯ ℊ ℓ ℴ ℝ, folded in [_fold] above).
const List<int> _mathLetterBases = [
  0x1D400, 0x1D41A, // bold
  0x1D434, 0x1D44E, // italic
  0x1D468, 0x1D482, // bold italic
  0x1D49C, 0x1D4B6, // script
  0x1D4D0, 0x1D4EA, // bold script
  0x1D504, 0x1D51E, // fraktur
  0x1D538, 0x1D552, // double-struck
  0x1D56C, 0x1D586, // bold fraktur
  0x1D5A0, 0x1D5BA, // sans-serif
  0x1D5D4, 0x1D5EE, // sans-serif bold
  0x1D608, 0x1D622, // sans-serif italic
  0x1D63C, 0x1D656, // sans-serif bold italic
  0x1D670, 0x1D68A, // monospace
];

/// Bidi / directional control characters: pure visual
/// spoofing in a name or listing (reverses rendered text),
/// never legitimate there.
bool hasBidiControls(String text) => text.runes.any((r) =>
    (r >= 0x202A && r <= 0x202E) ||
    (r >= 0x2066 && r <= 0x2069) ||
    r == 0x200E || r == 0x200F || r == 0x061C);

/// Lowercases, folds confusables/leet/fullwidth, and strips
/// everything that is not a letter/mark/digit (spaces,
/// punctuation, emoji, zero-width joiners, combining Latin
/// diacritics) so "A d m i n", "4dm1n", "Аdmin" (Cyrillic А),
/// "Trust-Pay" and "Ａdmin" (fullwidth) all normalise to the
/// same string. Myanmar combining marks are kept (they carry
/// the reserved Myanmar words); only the Latin combining
/// block U+0300–U+036F and variation selectors are dropped.
String normalizeDisplayName(String name) {
  final out = StringBuffer();
  for (final rune in name.toLowerCase().runes) {
    if (rune >= 0x0300 && rune <= 0x036F) continue; // combining accents
    if (rune >= 0xFE00 && rune <= 0xFE0F) continue; // variation selectors
    if (rune == 0x200B || rune == 0x200C || rune == 0x200D ||
        rune == 0xFEFF) {
      continue; // zero-width
    }
    var ch = String.fromCharCode(rune);
    // Circled / parenthesized letters (Ⓐⓓⓜⓘⓝ, ⒜⒟...),
    // the NFKC folds Dart cannot do natively.
    if (rune >= 0x24B6 && rune <= 0x24CF) {
      ch = String.fromCharCode(rune - 0x24B6 + 0x61);
    } else if (rune >= 0x24D0 && rune <= 0x24E9) {
      ch = String.fromCharCode(rune - 0x24D0 + 0x61);
    } else if (rune >= 0x249C && rune <= 0x24B5) {
      ch = String.fromCharCode(rune - 0x249C + 0x61);
    } else {
      // Mathematical alphanumeric blocks (𝐀𝐝𝐦𝐢𝐧, 𝗔𝗱𝗺𝗶𝗻,
      // 𝒜𝒹𝓂𝒾𝓃, 𝔄𝔡𝔪𝔦𝔫, monospace...): 13 styles, each a
      // capital block of 26 followed by a small block of 26.
      for (final base in _mathLetterBases) {
        if (rune >= base && rune < base + 26) {
          ch = String.fromCharCode(rune - base + 0x61);
          break;
        }
      }
    }
    // Fullwidth Latin/digits (Ａ-Ｚ ａ-ｚ ０-９) -> ASCII.
    if (rune >= 0xFF10 && rune <= 0xFF19) {
      ch = String.fromCharCode(rune - 0xFF10 + 0x30);
    } else if (rune >= 0xFF21 && rune <= 0xFF3A) {
      ch = String.fromCharCode(rune - 0xFF21 + 0x41).toLowerCase();
    } else if (rune >= 0xFF41 && rune <= 0xFF5A) {
      ch = String.fromCharCode(rune - 0xFF41 + 0x61);
    }
    final folded = _fold[ch] ?? ch;
    if (_keep.hasMatch(folded)) out.write(folded);
  }
  return out.toString();
}

/// True for an email-shaped string ("ko@example.com", also
/// with spaces around the @). Such a value must never be
/// shown or stored as a public name (re-audit H4).
bool isEmailLikeName(String name) {
  final compact = name.trim().replaceAll(RegExp(r'\s+'), '');
  return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(compact);
}

/// True when [name] impersonates TrustPay/Admin, is
/// email-shaped, or carries a link. Empty names are not
/// "reserved" (callers handle empty separately), but an
/// over-long name is never acceptable.
bool isReservedDisplayName(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return false;
  if (trimmed.length > kMaxDisplayNameLength) return true;
  if (hasBidiControls(trimmed) || hasLookalikeScript(trimmed)) return true;
  if (isEmailLikeName(trimmed)) return true;
  final lower = trimmed.toLowerCase();
  if (lower.contains('http') || lower.contains('www.')) return true;
  final normalized = normalizeDisplayName(trimmed);
  return _reservedWords.any(
    (w) => normalized.contains(normalizeDisplayName(w)),
  );
}

/// [name] trimmed for display/writing, or [fallback] when it
/// is empty/reserved/email-shaped. Used where the name comes
/// from the Google profile or a stored doc and the user
/// cannot edit it in-app — never block the action, just do
/// not publish an impersonating or email label.
String safeDisplayName(String? name, {required String fallback}) {
  final trimmed = name?.trim() ?? '';
  if (trimmed.isEmpty || isReservedDisplayName(trimmed)) return fallback;
  return trimmed;
}

/// The ONE name the client writes as agentName / sellerName /
/// chat senderName: the current display name (edited
/// users/{uid}.displayName, else the Google name — see
/// AuthService.currentDisplayName) when it passes
/// screening, else the generic role [fallback] ('Agent' /
/// 'Seller' / 'Buyer'). The email is NEVER used (re-audit
/// H4) — no email parameter exists anymore, so no call site
/// can leak it. The rules' isOwnName must accept exactly the
/// display name or the generic fallback label; keep the two
/// sides in sync (backend agent owns the rules side).
String ownDisplayName({
  String? displayName,
  required String fallback,
}) {
  final name = displayName?.trim() ?? '';
  if (name.isNotEmpty && !isReservedDisplayName(name)) return name;
  return fallback;
}

/// Listing free-text impersonation (re-audit2 Medium): a
/// seller must not title a listing "Admin Gary — KPay
/// လွှဲ" so the card itself redirects payment. Title and
/// platform is a short identity-like field, screened like
/// a display name (any reserved word). The title blocks
/// impersonation/payment words but allows a bare "admin"
/// ("admin role included" is a legit monetized listing).
/// The description
/// gets the payment-redirection subset only: a monetized
/// account legitimately says "admin role included", but
/// nobody legitimately writes TrustPay / KPay / KBZPay /
/// "Admin Gary" / escrow-support claims in a description.
/// Rules mirror: isReservedName (title/platform) and
/// isImpersonatingListingText (description) in
/// firestore.rules.
/// Exotic lookalike alphabets (circled, small caps,
/// modifier, mathematical, fullwidth...). Names fold these
/// before screening; listing text rejects them outright,
/// mirroring the exotic class in firestore.rules screens.
bool hasExoticLookalikes(String text) => text.runes.any((r) =>
    (r >= 0x249C && r <= 0x24E9) ||
    (r >= 0x1D00 && r <= 0x1D6A5) ||
    (r >= 0xFF10 && r <= 0xFF19) ||
    (r >= 0xFF21 && r <= 0xFF3A) ||
    (r >= 0xFF41 && r <= 0xFF5A) ||
    r == 0x026A || r == 0x0274 || r == 0x0299 || r == 0x0280 ||
    r == 0x028F || r == 0x0262 || r == 0x029C || r == 0x0585);


/// Contact/payment redirection in listing text (final audit
/// High): spaced brands (K Pay / K.Pay — normalize strips
/// separators so these already fold to kpay), messenger
/// handles/links and phone numbers that move payment outside
/// escrow. Myanmar numbers: 09xxxxxxxxx / +95 9...; any
/// 9+ digit run is treated as a phone/account number.
bool hasContactRedirection(String text) {
  final lower = text.toLowerCase();
  if (RegExp(r'(t\.me|telegram\.me|wa\.me|bit\.ly|tinyurl|facebook\.com|m\.me)/')
      .hasMatch(lower)) {
    return true;
  }
  final normalized = normalizeDisplayName(text);
  const blocked = [
    'telegram', 'whatsapp', 'viber', 'wavepay', 'ayapay',
    'cbpay', 'mobilebanking', 'kpay', 'kbzpay',
  ];
  if (blocked.any(normalized.contains)) return true;
  // Phone-like: optional +95/0 then 9 followed by 7-9 digits,
  // separators allowed; or any run of 9+ digits.
  final digitsOnly = text.replaceAll(RegExp(r'[^0-9]'), '');
  if (RegExp(r'(\+?95|0)9[0-9 .\-]{7,12}').hasMatch(text)) return true;
  if (RegExp(r'[0-9]{9,}').hasMatch(digitsOnly) &&
      RegExp(r'[0-9]').allMatches(text).length >= 9 &&
      RegExp(r'(09|\+95|959)').hasMatch(digitsOnly)) {
    return true;
  }
  return false;
}

/// Scripts with Latin lookalikes beyond the fold table
/// (IPA ɑ, Cherokee Ꭺ, Canadian Aboriginal, Runic...).
/// A display name using them falls back to the generic
/// label — no legitimate TrustPay name needs them.
bool hasLookalikeScript(String text) => text.runes.any((r) =>
    (r >= 0x0250 && r <= 0x02AF) ||
    (r >= 0x13A0 && r <= 0x13FF) ||
    (r >= 0x1400 && r <= 0x167F) ||
    (r >= 0x16A0 && r <= 0x16FF) ||
    (r >= 0xA640 && r <= 0xA69F) ||
    (r >= 0x1C80 && r <= 0x1C8F));

bool isImpersonatingListingTitle(String text) {
  // Like isReservedDisplayName but without the 60-char name
  // cap (titles may run to 120 chars).
  if (hasBidiControls(text) ||
      hasExoticLookalikes(text) ||
      hasLookalikeScript(text) ||
      hasContactRedirection(text) ||
      isEmailLikeName(text)) {
    return true;
  }
  final lower = text.toLowerCase();
  if (lower.contains('http') || lower.contains('www.')) {
    return true;
  }
  final normalized = normalizeDisplayName(text);
  const blocked = [
    'trustpay', 'kpay', 'kbzpay', 'admingary', 'gary',
    'official', 'escrow', 'support', 'moderator', 'helpdesk',
    'customerservice', 'customercare', 'တရားဝင်',
  ];
  return blocked.any(
    (w) => normalized.contains(normalizeDisplayName(w)),
  );
}

bool isImpersonatingListingDescription(String text) {
  if (hasBidiControls(text) ||
      hasExoticLookalikes(text) ||
      hasLookalikeScript(text) ||
      hasContactRedirection(text)) {
    return true;
  }
  final lower = text.toLowerCase();
  if (lower.contains('http') || lower.contains('www.')) {
    return true;
  }
  final normalized = normalizeDisplayName(text);
  const blocked = [
    'trustpay', 'kpay', 'kbzpay', 'admingary', 'escrowsupport',
    'trustpaysupport', 'officialsupport', 'customerservice',
  ];
  return blocked.any(normalized.contains);
}
