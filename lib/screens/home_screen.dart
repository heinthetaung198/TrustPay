import 'package:flutter/material.dart';

import '../data.dart';
import '../l10n.dart';
import '../rates.dart';
import '../widgets.dart';

/// Home tab: Ads card (business ad only, NO rate inside),
/// live Rate card (5 currencies, hourly street rates),
/// 3 category cards, 3 boosted merchants.
class HomeScreen extends StatefulWidget {
  final L10n l10n;
  final void Function(Merchant merchant) onOpenEscrow;
  const HomeScreen({
    required this.l10n,
    required this.onOpenEscrow,
    super.key,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final Future<LiveRates> _ratesFuture;

  L10n get l10n => widget.l10n;

  @override
  void initState() {
    super.initState();
    _ratesFuture = fetchLiveRates();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        _adsCard(context),
        _rateCard(context),
        SectionTitle(l10n('categories')),
        _categories(context),
        SectionTitle(l10n('boostedMerchants')),
        ...boostedMerchants.map(
          (m) => MerchantCard(
            merchant: m,
            l10n: l10n,
            onBuy: () => widget.onOpenEscrow(m),
            onSell: () => widget.onOpenEscrow(m),
          ),
        ),
        _trustStrip(context),
        const SizedBox(height: 24),
      ],
    );
  }

  /// Ads card — business ad only. Gold gradient + glow/shine effect.
  /// No exchange rate inside. Made BIG on purpose (Gary 2026-12-05):
  /// it is the hero card on Home, so it is taller, with a bigger icon
  /// and bigger text than every other card.
  Widget _adsCard(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          colors: [Color(0xFFB45309), Color(0xFFF59E0B), Color(0xFFFDE68A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: TpColors.gold.withValues(alpha: 0.35),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Stack(
        children: [
          // Shine diagonal.
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: CustomPaint(painter: _ShinePainter()),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(
                    Icons.phone_iphone,
                    size: 44,
                    color: TpColors.gold,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.25),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              l10n('ads'),
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                letterSpacing: 1,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Icon(Icons.auto_awesome,
                              size: 16, color: Colors.white),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        l10n('adTitle'),
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        l10n('adBody'),
                        style: const TextStyle(
                            fontSize: 14, color: Colors.white),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: Colors.white),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Live rate card — USD / THB / KRW / MYR / SGD street rates,
  /// refreshed hourly by the GitHub Action (rates.json).
  /// Shows demo rates until the live file loads or if it fails.
  Widget _rateCard(BuildContext context) {
    return FutureBuilder<LiveRates>(
      future: _ratesFuture,
      initialData: LiveRates(
        updatedAt: DateTime.now(),
        rates: demoRates,
        isLive: false,
      ),
      builder: (context, snapshot) {
        final rates = snapshot.data ??
            LiveRates(
              updatedAt: DateTime.now(),
              rates: demoRates,
              isLive: false,
            );
        final t = rates.updatedAt.toLocal();
        final hhmm =
            '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
        return Card(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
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
                    Text(l10n('rateTitle'),
                        style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        rates.isLive
                            ? '${l10n('rateUpdatedAt')} $hhmm'
                            : l10n('rateDemoNote'),
                        textAlign: TextAlign.end,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 11, color: TpColors.muted),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                // Buy / Sell column headers, aligned with the values.
                Row(
                  children: [
                    const SizedBox(width: 46),
                    const Expanded(child: SizedBox()),
                    SizedBox(
                      width: 78,
                      child: Text(
                        l10n('buy'),
                        textAlign: TextAlign.end,
                        style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: TpColors.green),
                      ),
                    ),
                    SizedBox(
                      width: 78,
                      child: Text(
                        l10n('sell'),
                        textAlign: TextAlign.end,
                        style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: TpColors.red),
                      ),
                    ),
                  ],
                ),
                ...rates.rates.map(_rateRow),
                const SizedBox(height: 6),
                Text(
                  rates.isLive
                      ? l10n('rateLiveNote')
                      : l10n('rateDemoNote'),
                  style:
                      const TextStyle(fontSize: 11, color: TpColors.muted),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// One compact row: CODE — base amount = Buy value (green) / Sell value
  /// (red). The base is the familiar round amount for that corridor
  /// (see kRateDisplay in rates.dart), e.g. THB "100,000 MMK = ฿641".
  Widget _rateRow(CurrencyRate r) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(
            width: 46,
            child: Text(
              r.code,
              style: const TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ),
          Expanded(
            child: Text(
              r.baseLabel,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11.5, color: TpColors.muted),
            ),
          ),
          SizedBox(
            width: 78,
            child: Text(
              r.displayBuy,
              textAlign: TextAlign.end,
              style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: TpColors.green),
            ),
          ),
          SizedBox(
            width: 78,
            child: Text(
              r.displaySell,
              textAlign: TextAlign.end,
              style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: TpColors.red),
            ),
          ),
        ],
      ),
    );
  }

  Widget _categories(BuildContext context) {
    final items = [
      (Icons.swap_horiz, l10n('moneyTransfer'), Market.money),
      (Icons.sports_esports, l10n('gameAccounts'), Market.game),
      (Icons.monetization_on, l10n('monetizedAccounts'), Market.monetized),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: items.map((item) {
          return Expanded(
            child: Card(
              margin: const EdgeInsets.only(right: 8),
              elevation: 0,
              color: TpColors.card,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: TpColors.border),
              ),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
                child: Column(
                  children: [
                    Icon(item.$1, size: 24, color: TpColors.blue),
                    const SizedBox(height: 6),
                    Text(
                      item.$2,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 11.5, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _trustStrip(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: TpColors.blueLight,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(Icons.shield_outlined, color: TpColors.blue, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n('escrowProtected'),
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w700)),
                Text(l10n('escrowNote'),
                    style: const TextStyle(fontSize: 12, color: TpColors.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Diagonal shine band for the Ads card.
class _ShinePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.18)
      ..style = PaintingStyle.fill;
    final path = Path()
      ..moveTo(size.width * 0.55, 0)
      ..lineTo(size.width * 0.75, 0)
      ..lineTo(size.width * 0.45, size.height)
      ..lineTo(size.width * 0.25, size.height)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
