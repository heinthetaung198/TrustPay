import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'l10n.dart';

/// Design tokens — approved palette:
/// white + blue base, Buy green, Sell red, Boost/Star gold, Online green.
class TpColors {
  static const Color blue = Color(0xFF1565D8);
  static const Color blueDark = Color(0xFF0D47A1);
  static const Color blueLight = Color(0xFFE8F0FE);
  static const Color bg = Color(0xFFF6F8FB);
  static const Color card = Colors.white;
  static const Color text = Color(0xFF1A1D21);
  static const Color muted = Color(0xFF6B7280);
  static const Color green = Color(0xFF16A34A);
  static const Color red = Color(0xFFDC2626);
  static const Color gold = Color(0xFFD97706);
  static const Color goldLight = Color(0xFFFEF3C7);
  static const Color border = Color(0xFFE5E7EB);
}

/// Line height that gives Myanmar stacked diacritics room: the
/// vowel signs and medials stack above/below the base consonant,
/// so at the default ~1.0–1.2 height the marks touch neighbouring
/// glyphs and poke outside tight pills and buttons. 1.4 keeps them
/// inside their backgrounds. Applied to the theme text styles and
/// to every inline style that can carry Myanmar text.
const double kMyLineHeight = 1.4;

class TpTheme {
  static ThemeData light() {
    return ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: TpColors.blue,
        primary: TpColors.blue,
      ),
      scaffoldBackgroundColor: TpColors.bg,
      // Myanmar fallback for the test goldens (and any device whose
      // default font lacks Myanmar glyphs): the engine skips a
      // family it cannot resolve, so on phones this is a no-op —
      // the system font already handles Myanmar there.
      fontFamilyFallback: const ['Noto Sans Myanmar'],
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: TpColors.text,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: TpColors.text,
          height: kMyLineHeight,
          fontFamilyFallback: ['Noto Sans Myanmar'],
        ),
      ),
      textTheme: const TextTheme(
        // Compact text, normal sizes — no oversized headings.
        // Every style carries kMyLineHeight so Myanmar stacked
        // diacritics never touch neighbouring lines.
        titleLarge: TextStyle(
            fontSize: 17, fontWeight: FontWeight.w700, height: kMyLineHeight),
        titleMedium: TextStyle(
            fontSize: 15, fontWeight: FontWeight.w700, height: kMyLineHeight),
        titleSmall: TextStyle(
            fontSize: 14, fontWeight: FontWeight.w600, height: kMyLineHeight),
        bodyMedium:
            TextStyle(fontSize: 13.5, height: kMyLineHeight),
        bodySmall: TextStyle(
            fontSize: 12.5, color: TpColors.muted, height: kMyLineHeight),
        labelMedium: TextStyle(
            fontSize: 13, fontWeight: FontWeight.w600, height: kMyLineHeight),
      ),
    );
  }
}

/// Small section header, compact.
class SectionTitle extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  const SectionTitle(this.title, {super.key, this.action, this.onAction});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Row(
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const Spacer(),
          if (action != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 0),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(action!,
                  style: const TextStyle(fontSize: 12, color: TpColors.blue)),
            ),
        ],
      ),
    );
  }
}

/// Gold BOOST badge.
class BoostBadge extends StatelessWidget {
  final L10n l10n;
  const BoostBadge(this.l10n, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: TpColors.gold,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.star, size: 10, color: Colors.white),
          const SizedBox(width: 2),
          Text(
            l10n('boost'),
            style: const TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

/// Green "Trust Verified" badge.
class VerifiedBadge extends StatelessWidget {
  final L10n l10n;
  const VerifiedBadge(this.l10n, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: TpColors.green.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.verified, size: 11, color: TpColors.green),
          const SizedBox(width: 3),
          Text(
            l10n('trustVerified'),
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: TpColors.green,
              height: kMyLineHeight,
            ),
          ),
        ],
      ),
    );
  }
}

/// Online dot + label.
class OnlineDot extends StatelessWidget {
  final bool online;
  final L10n l10n;
  const OnlineDot({required this.online, required this.l10n, super.key});

  @override
  Widget build(BuildContext context) {
    final color = online ? TpColors.green : TpColors.muted;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          online ? l10n('online') : l10n('offline'),
          style: TextStyle(
              fontSize: 11, color: color, height: kMyLineHeight),
        ),
      ],
    );
  }
}

/// Star rating, compact.
class RatingStars extends StatelessWidget {
  final double rating;
  const RatingStars(this.rating, {super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.star, size: 13, color: TpColors.gold),
        const SizedBox(width: 2),
        Text(
          rating.toStringAsFixed(1),
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

/// Currency chips: symbol + soft tint per currency.
/// Shared by the Home rate card and the Marketplace listing cards.
const Map<String, ({String symbol, Color bg, Color fg})> kCurrencyChips = {
  'USD': (symbol: '\$', bg: Color(0xFFE8F0FE), fg: TpColors.blue),
  'THB': (symbol: '฿', bg: Color(0xFFD1FAE5), fg: Color(0xFF047857)),
  'KRW': (symbol: '₩', bg: Color(0xFFEDE9FE), fg: Color(0xFF6D28D9)),
  'MYR': (symbol: 'RM', bg: Color(0xFFFFEDD5), fg: Color(0xFFC2410C)),
  'SGD': (symbol: 'S\$', bg: Color(0xFFFFE4E6), fg: Color(0xFFBE123C)),
};

/// Flag per currency, shown before the chip. The code text stays
/// next to it (in the row label / price text), so the row is still
/// readable where flags don't render.
const Map<String, String> kCurrencyFlags = {
  'USD': '🇺🇸',
  'THB': '🇹🇭',
  'KRW': '🇰🇷',
  'MYR': '🇲🇾',
  'SGD': '🇸🇬',
};

/// Currency chip: flag + round currency symbol, e.g. "🇺🇸 $".
/// The flag is a separate Text so the symbol stays readable on its
/// own; the code text (USD/THB/…) sits next to the chip in the row.
class CurrencyChip extends StatelessWidget {
  final String code;
  const CurrencyChip(this.code, {super.key});

  @override
  Widget build(BuildContext context) {
    final chip = kCurrencyChips[code] ??
        (symbol: code, bg: TpColors.blueLight, fg: TpColors.blue);
    final flag = kCurrencyFlags[code];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (flag != null)
          Text(flag, style: const TextStyle(fontSize: 16)),
        if (flag != null) const SizedBox(width: 4),
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: chip.bg, shape: BoxShape.circle),
          child: Text(
            chip.symbol,
            style: TextStyle(
              fontSize: chip.symbol.length > 1 ? 10 : 14,
              fontWeight: FontWeight.w800,
              color: chip.fg,
            ),
          ),
        ),
      ],
    );
  }
}

/// Small "New" badge for merchants with no trades yet.
class NewBadge extends StatelessWidget {
  final L10n l10n;
  const NewBadge(this.l10n, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: TpColors.blueLight,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        l10n('newBadge'),
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: TpColors.blue,
          height: kMyLineHeight,
        ),
      ),
    );
  }
}

/// Small Buy (green) / Sell (red) buttons used on merchant cards.
class BuySellButtons extends StatelessWidget {
  final L10n l10n;
  final VoidCallback onBuy;
  final VoidCallback onSell;
  const BuySellButtons({
    required this.l10n,
    required this.onBuy,
    required this.onSell,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 32,
            child: ElevatedButton(
              onPressed: onBuy,
              style: ElevatedButton.styleFrom(
                backgroundColor: TpColors.green,
                foregroundColor: Colors.white,
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Text(l10n('buy'), style: const TextStyle(fontSize: 13)),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SizedBox(
            height: 32,
            child: OutlinedButton(
              onPressed: onSell,
              style: OutlinedButton.styleFrom(
                foregroundColor: TpColors.red,
                side: const BorderSide(color: TpColors.red),
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Text(l10n('sell'), style: const TextStyle(fontSize: 13)),
            ),
          ),
        ),
      ],
    );
  }
}

/// Status badge for order history.
class StatusBadge extends StatelessWidget {
  final String status;
  final L10n l10n;
  const StatusBadge({required this.status, required this.l10n, super.key});

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg, String label) = switch (status) {
      'active' => (
          TpColors.blueLight,
          TpColors.blue,
          l10n('statusActive'),
        ),
      'completed' => (
          TpColors.green.withValues(alpha: 0.12),
          TpColors.green,
          l10n('statusCompleted'),
        ),
      _ => (
          TpColors.goldLight,
          TpColors.gold,
          l10n('statusDisputed'),
        ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }
}

/// Formats an int as e.g. 454,500.
String formatMmk(int value) {
  final s = value.toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return buf.toString();
}

/// Formats a foreign-currency amount, e.g. 10 -> "10", 1000 -> "1,000",
/// 12.5 -> "12.5". Whole numbers never show ".00".
String formatForeign(double value) {
  final fixed = value.toStringAsFixed(2);
  final trimmed = fixed
      .replaceAll(RegExp(r'0+$'), '')
      .replaceAll(RegExp(r'\.$'), '');
  final parts = trimmed.split('.');
  final intPart = parts[0].replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
    (m) => '${m[1]},',
  );
  return parts.length > 1 ? '$intPart.${parts[1]}' : intPart;
}

/// Live thousands-separator formatter for amount inputs: "100000"
/// becomes "100,000" as the user types, decimals preserved
/// ("10000.5" -> "10,000.5"). Non-numeric input is rejected
/// (the previous value is kept). The cursor is kept after the same
/// digit it was after before formatting, so typing at the end
/// feels normal and editing in the middle does not jump.
class ThousandsSeparatorFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    // Strip separators the previous format inserted, then validate
    // what is left: digits with at most one decimal point.
    final raw = newValue.text.replaceAll(',', '');
    if (raw.isEmpty) return newValue;
    if (!RegExp(r'^\d*\.?\d*$').hasMatch(raw)) return oldValue;
    final dot = raw.indexOf('.');
    final intPart = dot == -1 ? raw : raw.substring(0, dot);
    final fracPart = dot == -1 ? null : raw.substring(dot + 1);
    final formatted =
        fracPart == null ? _group(intPart) : '${_group(intPart)}.$fracPart';
    if (formatted == newValue.text) return newValue;
    // Digits before the cursor in what the user typed (commas
    // don't count) -> put the cursor after that many digits in
    // the formatted text.
    final cursor = newValue.selection.baseOffset < 0
        ? newValue.text.length
        : newValue.selection.baseOffset;
    var digitsBefore = 0;
    for (var i = 0; i < cursor && i < newValue.text.length; i++) {
      final c = newValue.text.codeUnitAt(i);
      if (c >= 48 && c <= 57) digitsBefore++;
    }
    var newOffset = 0;
    var seen = 0;
    while (newOffset < formatted.length && seen < digitsBefore) {
      final c = formatted.codeUnitAt(newOffset);
      if (c >= 48 && c <= 57) seen++;
      newOffset++;
    }
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: newOffset),
    );
  }

  /// "1000000" -> "1,000,000"; leading zeros collapse to one.
  String _group(String digits) {
    final s = digits.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
  }
}
