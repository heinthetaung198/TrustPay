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
        return Container(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          decoration: BoxDecoration(
            color: TpColors.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: TpColors.blue.withValues(alpha: 0.14)),
            boxShadow: [
              BoxShadow(
                color: TpColors.blue.withValues(alpha: 0.07),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header: icon + title + Live dot + updated time.
                Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: TpColors.blueLight,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.currency_exchange,
                          size: 16, color: TpColors.blue),
                    ),
                    const SizedBox(width: 8),
                    Text(l10n('rateTitle'),
                        style: Theme.of(context).textTheme.titleSmall),
                    if (rates.isLive) ...[
                      const SizedBox(width: 8),
                      Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          color: TpColors.green,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Text(
                        'Live',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: TpColors.green),
                      ),
                    ],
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
                const SizedBox(height: 10),
                Container(height: 1, color: TpColors.border),
                const SizedBox(height: 4),
                // Buy / Sell column headers, aligned with the values.
                Row(
                  children: [
                    const SizedBox(width: 76),
                    const Expanded(child: SizedBox()),
                    SizedBox(
                      width: 72,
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
                      width: 72,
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
                for (var i = 0; i < rates.rates.length; i++)
                  _rateRow(rates.rates[i], i == rates.rates.length - 1),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(Icons.info_outline,
                        size: 13, color: TpColors.muted),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        rates.isLive
                            ? l10n('rateLiveNote')
                            : l10n('rateDemoNote'),
                        style: const TextStyle(
                            fontSize: 11, color: TpColors.muted),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Currency chips: symbol + soft tint per currency.
  static const Map<String, ({String symbol, Color bg, Color fg})>
      _currencyChips = {
    'USD': (symbol: '\$', bg: Color(0xFFE8F0FE), fg: TpColors.blue),
    'THB': (symbol: '฿', bg: Color(0xFFD1FAE5), fg: Color(0xFF047857)),
    'KRW': (symbol: '₩', bg: Color(0xFFEDE9FE), fg: Color(0xFF6D28D9)),
    'MYR': (symbol: 'RM', bg: Color(0xFFFFEDD5), fg: Color(0xFFC2410C)),
    'SGD': (symbol: 'S\$', bg: Color(0xFFFFE4E6), fg: Color(0xFFBE123C)),
  };

  /// One row: currency chip + CODE + base amount = Buy (green) / Sell
  /// (red). The THB row is highlighted gold — it is the only corridor
  /// quoted per 100,000 MMK (တစ်သိန်း), see kRateDisplay in rates.dart.
  Widget _rateRow(CurrencyRate r, bool isLast) {
    final chip = _currencyChips[r.code] ??
        (symbol: r.code, bg: TpColors.blueLight, fg: TpColors.blue);
    final isThb = r.code == 'THB';
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 8),
      decoration: BoxDecoration(
        color: isThb ? TpColors.goldLight : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        border: isLast
            ? null
            : const Border(
                bottom: BorderSide(color: TpColors.border, width: 0.5)),
      ),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration:
                BoxDecoration(color: chip.bg, shape: BoxShape.circle),
            child: Text(
              chip.symbol,
              style: TextStyle(
                fontSize: chip.symbol.length > 1 ? 10 : 14,
                fontWeight: FontWeight.w800,
                color: chip.fg,
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 40,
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
              style: TextStyle(
                fontSize: 11.5,
                fontWeight:
                    isThb ? FontWeight.w700 : FontWeight.w400,
                color: isThb ? TpColors.gold : TpColors.muted,
              ),
            ),
          ),
          SizedBox(
            width: 72,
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
            width: 72,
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
