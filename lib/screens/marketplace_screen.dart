import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data.dart';
import '../l10n.dart';
import '../listings_store.dart';
import '../rates.dart';
import '../rates_store.dart';
import '../widgets.dart';
import 'post_listing_screen.dart';

/// Marketplace tab: merchant money-transfer listings, priced by a
/// margin ("shave") off TrustPay's live reference rate — so a
/// listing's rate moves automatically when our rate moves.
/// Starts empty; merchants post listings with the button on top.
class MarketplaceScreen extends StatelessWidget {
  final L10n l10n;
  final void Function(Listing listing) onOpenEscrow;
  const MarketplaceScreen({
    required this.l10n,
    required this.onOpenEscrow,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final listings = context.watch<ListingsStore>().listings;
    final rates = context.watch<RatesStore>().rates;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton.icon(
              key: const ValueKey('postListingButton'),
              onPressed: () => _openPostListing(context),
              icon: const Icon(Icons.add, size: 18),
              label: Text(l10n('postListing'),
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w700)),
              style: ElevatedButton.styleFrom(
                backgroundColor: TpColors.blue,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: listings.isEmpty
              ? _emptyState(context)
              : ListView(
                  children: [
                    const SizedBox(height: 8),
                    ...listings.map((l) {
                      final rate = rateForCode(rates.rates, l.currency);
                      if (rate == null) return const SizedBox.shrink();
                      return _listingCard(context, l, rate);
                    }),
                    const SizedBox(height: 24),
                  ],
                ),
        ),
      ],
    );
  }

  Future<void> _openPostListing(BuildContext context) async {
    final posted = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PostListingScreen(l10n: l10n),
      ),
    );
    if (posted == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n('listingPosted'))),
      );
    }
  }

  Widget _emptyState(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: TpColors.blueLight,
                borderRadius: BorderRadius.circular(32),
              ),
              child: const Icon(Icons.storefront_outlined,
                  size: 32, color: TpColors.blue),
            ),
            const SizedBox(height: 12),
            Text(
              l10n('noListings'),
              style: const TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              l10n('noListingsSub'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: TpColors.muted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _listingCard(BuildContext context, Listing listing, CurrencyRate rate) {
    final l10n = this.l10n;
    // Effective rate = live reference minus the merchant's margin.
    // Recomputed on every build, so it follows our rate automatically.
    final effectiveText = effectiveRateText(rate, listing.side, listing.margin);
    final merchantSells = listing.side == 'sell';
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
                CurrencyChip(listing.currency),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    listing.merchantName,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w700),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                NewBadge(l10n),
                const SizedBox(width: 6),
                Text(
                  '0 ${l10n('trades')}',
                  style:
                      const TextStyle(fontSize: 11, color: TpColors.muted),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: merchantSells
                        ? TpColors.green.withValues(alpha: 0.12)
                        : TpColors.red.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    merchantSells
                        ? l10n('merchantSells')
                        : l10n('merchantBuys'),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color:
                          merchantSells ? TpColors.green : TpColors.red,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    '${formatForeign(listing.minAmount)} – '
                    '${formatForeign(listing.maxAmount)} ${listing.currency}',
                    overflow: TextOverflow.ellipsis,
                    style:
                        const TextStyle(fontSize: 12, color: TpColors.muted),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Flexible(
                  child: Text(
                    effectiveText,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: TpColors.blueDark,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  // Keep the margin visible so the merchant's shave
                  // is transparent to the customer.
                  '-${rate.formatDisplay(listing.margin)}',
                  style:
                      const TextStyle(fontSize: 12, color: TpColors.muted),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 36,
              child: merchantSells
                  ? ElevatedButton(
                      onPressed: () => onOpenEscrow(listing),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: TpColors.green,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: Text(l10n('buy'),
                          style: const TextStyle(fontSize: 13)),
                    )
                  : OutlinedButton(
                      onPressed: () => onOpenEscrow(listing),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: TpColors.red,
                        side: const BorderSide(color: TpColors.red),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: Text(l10n('sell'),
                          style: const TextStyle(fontSize: 13)),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
