import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_badge.dart';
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

/// Release builds replace a throwing widget with a full-size grey
/// ErrorWidget — inside a ListView that grey box expands to fill
/// the whole tab (Gary's Profile, 2026-12-18, twice). Install a
/// bounded, visible error card instead so one bad section can
/// never blank a whole screen; the rest of the tab stays usable.
void installTpErrorWidget() {
  ErrorWidget.builder = (details) => const TpErrorCard();
}

class TpErrorCard extends StatelessWidget {
  const TpErrorCard({super.key});
  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('tpErrorCard'),
      height: 72,
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: TpColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: TpColors.border),
      ),
      child: const Text(
        'Something went wrong. Please reopen the app.',
        style: TextStyle(
            fontSize: 13, color: TpColors.muted, height: kMyLineHeight),
      ),
    );
  }
}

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

/// Red count pill (Gary 2026-12-19: red 1, 2 badges like
/// Messenger). Hidden at 0, capped at 99+. White bold digits
/// on TpColors.red; sized for a tab/bell icon corner and for
/// section titles.
class TpCountBadge extends StatelessWidget {
  final int count;
  const TpCountBadge({required this.count, super.key});

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    return Container(
      constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: TpColors.red,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: Colors.white, width: 1.5),
      ),
      child: Text(
        formatBadgeCount(count),
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: Colors.white,
          height: 1.2,
        ),
      ),
    );
  }
}

/// An icon with a red count badge on its top-right corner
/// (Orders tab, AppBar bell). Badge hidden at 0.
class TpBadgedIcon extends StatelessWidget {
  final IconData icon;
  final int count;
  final double size;
  final Key? badgeKey;
  const TpBadgedIcon({
    required this.icon,
    required this.count,
    this.size = 24,
    this.badgeKey,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(icon, size: size),
        if (count > 0)
          Positioned(
            top: -7,
            right: -10,
            child: TpCountBadge(key: badgeKey, count: count),
          ),
      ],
    );
  }
}

/// Small section header, compact. [badgeCount] adds the red
/// count pill after the title (pending orders/applications).
class SectionTitle extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  final int badgeCount;
  const SectionTitle(this.title,
      {super.key, this.action, this.onAction, this.badgeCount = 0});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium),
                ),
                if (badgeCount > 0) ...[
                  const SizedBox(width: 6),
                  TpCountBadge(count: badgeCount),
                ],
              ],
            ),
          ),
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

/// Small white info card: a compact title + body, used by the
/// Settings / Help / Boost / Wallet screens. Same card style as
/// the rest of the app (white, 1px border, radius 12). `highlight`
/// tints the card (e.g. gold for the Boost next step) when set.
/// The icon sits in a tinted chip so the card reads as designed
/// rather than plain text (white chip on a tinted card, blue chip
/// on a white card; gold icon on the gold card).
class InfoCard extends StatelessWidget {
  final String title;
  final String body;
  final IconData? icon;
  final Widget? leading;
  final Color? highlight;
  const InfoCard({
    required this.title,
    required this.body,
    this.icon,
    this.leading,
    this.highlight,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final tinted = highlight != null;
    final chipColor = tinted ? Colors.white : TpColors.blueLight;
    final iconColor =
        highlight == TpColors.goldLight ? TpColors.gold : TpColors.blue;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      elevation: 0,
      color: highlight ?? TpColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: TpColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (leading != null) ...[
                  leading!,
                  const SizedBox(width: 10),
                ] else if (icon != null) ...[
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: chipColor,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(icon, size: 18, color: iconColor),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Text(title,
                      style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          height: kMyLineHeight)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(body,
                style: const TextStyle(
                    fontSize: 13.5, height: kMyLineHeight)),
          ],
        ),
      ),
    );
  }
}

/// Screen header for the pushed Profile sub-screens: a tinted
/// icon chip + the screen title. The persistent TrustPay AppBar
/// no longer carries the screen title (it keeps the TrustPay
/// logo + language + bell), so each sub-screen states its own
/// title here instead.
class TpScreenHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final Color? iconBackground;
  final Color? iconColor;
  const TpScreenHeader({
    required this.icon,
    required this.title,
    this.iconBackground,
    this.iconColor,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: iconBackground ?? TpColors.blueLight,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 22, color: iconColor ?? TpColors.blue),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(title,
                style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    height: kMyLineHeight)),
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

/// Small green verified mark beside a name (Gary 2026-12-21):
/// admin-granted only, tooltip 'Verified / အတည်ပြုပြီး'.
class GreenMark extends StatelessWidget {
  final L10n l10n;
  const GreenMark(this.l10n, {super.key});
  @override
  Widget build(BuildContext context) => Tooltip(
        message: l10n('verifiedOnly'),
        child: Semantics(
          label: l10n('verifiedOnly'),
          child: const Icon(Icons.verified,
              key: ValueKey('greenMark'), size: 15, color: TpColors.green),
        ),
      );
}

/// Name + green mark when [verified]; name ellipsizes, mark
/// never gets squeezed out.
class NameWithGreenMark extends StatelessWidget {
  final String name;
  final bool verified;
  final L10n l10n;
  final TextStyle style;
  const NameWithGreenMark({
    required this.name,
    required this.verified,
    required this.l10n,
    required this.style,
    super.key,
  });
  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(name, style: style, overflow: TextOverflow.ellipsis),
          ),
          if (verified) ...[
            const SizedBox(width: 4),
            GreenMark(l10n),
          ],
        ],
      );
}

/// Admin green-mark grant/remove switch with label; caller
/// performs the write and shows success/failure.
class GreenMarkToggle extends StatelessWidget {
  final L10n l10n;
  final bool verified;
  final ValueChanged<bool>? onChanged;
  const GreenMarkToggle({
    required this.l10n,
    required this.verified,
    required this.onChanged,
    super.key,
  });
  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (verified) GreenMark(l10n),
          const SizedBox(width: 2),
          Flexible(
            child: Text(l10n('greenMark'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 11.5, height: kMyLineHeight)),
          ),
          Switch(
            key: const ValueKey('greenMarkSwitch'),
            value: verified,
            activeThumbColor: TpColors.green,
            onChanged: onChanged,
          ),
        ],
      );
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
  if (!value.isFinite) return '0';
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

/// The four-colour Google "G" mark, drawn in code — the project
/// has no Google logo asset and adds no dependency for one. Arcs
/// are clockwise from 3 o'clock (canvas angles): red top-right,
/// yellow bottom-right, green bottom, blue the rest (left + top).
/// The gap on the right is where the horizontal blue bar joins
/// the ring, as in the real mark.
class GoogleGMark extends StatelessWidget {
  const GoogleGMark({this.size = 18, super.key});

  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(size: Size(size, size), painter: _GoogleGPainter());
  }
}

class _GoogleGPainter extends CustomPainter {
  static const _blue = Color(0xFF4285F4);
  static const _red = Color(0xFFEA4335);
  static const _yellow = Color(0xFFFBBC05);
  static const _green = Color(0xFF34A853);

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.20;
    final radius = (size.width - stroke) / 2;
    final center = Offset(size.width / 2, size.height / 2);
    final rect = Rect.fromCircle(center: center, radius: radius);
    const deg = 3.141592653589793 / 180;
    Paint arc(Color color) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;
    canvas.drawArc(rect, -70 * deg, 50 * deg, false, arc(_red));
    canvas.drawArc(rect, 10 * deg, 50 * deg, false, arc(_yellow));
    canvas.drawArc(rect, 60 * deg, 40 * deg, false, arc(_green));
    canvas.drawArc(rect, 100 * deg, 190 * deg, false, arc(_blue));
    // Horizontal bar: blue, from the centre to the ring's right edge.
    canvas.drawRect(
      Rect.fromLTRB(center.dx, center.dy - stroke / 2,
          center.dx + radius + stroke / 2, center.dy + stroke / 2),
      Paint()..color = _blue,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Google-style sign-in button: white background, 1px border, the
/// four-colour Google "G" mark, dark label. Replaces the old
/// full-width solid-blue slab. Style-only: callers keep their own
/// sizing (Dashboard / Profile wrap it in 44px, Marketplace in
/// 56px) and their own onPressed behaviour.
class GoogleSignInButton extends StatelessWidget {
  const GoogleSignInButton(
      {required this.label, required this.onPressed, super.key});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: TpColors.text,
        side: const BorderSide(color: TpColors.border),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const GoogleGMark(size: 18),
          const SizedBox(width: 10),
          Flexible(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    height: kMyLineHeight)),
          ),
        ],
      ),
    );
  }
}
