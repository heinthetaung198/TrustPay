import 'package:flutter/material.dart';

import 'data.dart';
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

class TpTheme {
  static ThemeData light() {
    return ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: TpColors.blue,
        primary: TpColors.blue,
      ),
      scaffoldBackgroundColor: TpColors.bg,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: TpColors.text,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: TpColors.text,
        ),
      ),
      textTheme: const TextTheme(
        // Compact text, normal sizes — no oversized headings.
        titleLarge: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        titleMedium: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        titleSmall: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        bodyMedium: TextStyle(fontSize: 13.5),
        bodySmall: TextStyle(fontSize: 12.5, color: TpColors.muted),
        labelMedium: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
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
          style: TextStyle(fontSize: 11, color: color),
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

/// Merchant small card (home + marketplace). Compact, Claude-style.
class MerchantCard extends StatelessWidget {
  final Merchant merchant;
  final L10n l10n;
  final VoidCallback onBuy;
  final VoidCallback onSell;
  const MerchantCard({
    required this.merchant,
    required this.l10n,
    required this.onBuy,
    required this.onSell,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      elevation: 0,
      color: TpColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: TpColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: TpColors.blueLight,
                  child: Text(
                    merchant.name[0],
                    style: const TextStyle(
                      color: TpColors.blue,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              merchant.name,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (merchant.verified) ...[
                            const SizedBox(width: 4),
                            const Icon(Icons.verified,
                                size: 14, color: TpColors.blue),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Wrap(
                        spacing: 8,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          RatingStars(merchant.rating),
                          Text(
                            '${merchant.trades} ${l10n('trades')}',
                            style: const TextStyle(
                                fontSize: 11, color: TpColors.muted),
                          ),
                          OnlineDot(
                              online: merchant.online, l10n: l10n),
                        ],
                      ),
                    ],
                  ),
                ),
                if (merchant.boosted) BoostBadge(l10n),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  '${merchant.rate} MMK/USD',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: TpColors.blueDark,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '${merchant.completion}% ${l10n('completed')}',
                  style:
                      const TextStyle(fontSize: 11, color: TpColors.muted),
                ),
              ],
            ),
            const SizedBox(height: 10),
            BuySellButtons(l10n: l10n, onBuy: onBuy, onSell: onSell),
          ],
        ),
      ),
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
