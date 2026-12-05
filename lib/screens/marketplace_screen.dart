import 'package:flutter/material.dart';

import '../data.dart';
import '../l10n.dart';
import '../widgets.dart';

/// Marketplace tab: 3 market tabs, filter chips, boosted card on top,
/// listing small cards with Trust Verified badge and Order button.
class MarketplaceScreen extends StatefulWidget {
  final L10n l10n;
  final void Function(Merchant merchant) onOpenEscrow;
  const MarketplaceScreen({
    required this.l10n,
    required this.onOpenEscrow,
    super.key,
  });

  @override
  State<MarketplaceScreen> createState() => _MarketplaceScreenState();
}

class _MarketplaceScreenState extends State<MarketplaceScreen> {
  Market _market = Market.money;
  String _filter = 'all';

  @override
  Widget build(BuildContext context) {
    final l10n = widget.l10n;
    final listings = demoListings.where((l) {
      if (l.market != _market) return false;
      if (_filter == 'verified' && !l.merchant.verified) return false;
      if (_filter == 'online' && !l.merchant.online) return false;
      return true;
    }).toList();
    if (_filter == 'lowest') {
      listings.sort((a, b) => a.merchant.rate.compareTo(b.merchant.rate));
    }
    final boosted =
        listings.where((l) => l.boosted).toList(growable: false);

    return Column(
      children: [
        _marketTabs(l10n),
        _filterChips(l10n),
        Expanded(
          child: ListView(
            children: [
              if (boosted.isNotEmpty) ...[
                SectionTitle(l10n('boostedMerchants')),
                ...boosted.map((l) => _listingCard(l)),
              ],
              SectionTitle(l10n('marketplace')),
              ...listings.map((l) => _listingCard(l)),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ],
    );
  }

  Widget _marketTabs(L10n l10n) {
    final tabs = [
      (Market.money, l10n('moneyTransfer')),
      (Market.game, l10n('gameAccounts')),
      (Market.monetized, l10n('monetizedAccounts')),
    ];
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: tabs.map((t) {
          final selected = _market == t.$1;
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: ChoiceChip(
                label: Text(t.$2, style: const TextStyle(fontSize: 11.5)),
                selected: selected,
                onSelected: (_) => setState(() => _market = t.$1),
                selectedColor: TpColors.blue,
                labelStyle: TextStyle(
                    color: selected ? Colors.white : TpColors.text),
                backgroundColor: TpColors.bg,
                side: BorderSide.none,
                padding: EdgeInsets.zero,
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _filterChips(L10n l10n) {
    final chips = [
      ('all', l10n('all')),
      ('verified', l10n('verifiedOnly')),
      ('online', l10n('onlineOnly')),
      ('lowest', l10n('lowestRate')),
    ];
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: chips.map((c) {
            final selected = _filter == c.$1;
            return Padding(
              padding: const EdgeInsets.only(right: 6),
              child: FilterChip(
                label: Text(c.$2, style: const TextStyle(fontSize: 12)),
                selected: selected,
                onSelected: (_) => setState(() => _filter = c.$1),
                selectedColor: TpColors.blueLight,
                checkmarkColor: TpColors.blue,
                side: const BorderSide(color: TpColors.border),
                backgroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 4),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _listingCard(Listing listing) {
    final l10n = widget.l10n;
    final m = listing.merchant;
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
                Expanded(
                  child: Text(
                    listing.title,
                    style: const TextStyle(
                        fontSize: 13.5, fontWeight: FontWeight.w700),
                  ),
                ),
                if (listing.boosted) BoostBadge(l10n),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                CircleAvatar(
                  radius: 13,
                  backgroundColor: TpColors.blueLight,
                  child: Text(m.name[0],
                      style: const TextStyle(
                          fontSize: 12,
                          color: TpColors.blue,
                          fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    m.name,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
                const SizedBox(width: 6),
                RatingStars(m.rating),
                const SizedBox(width: 6),
                Text(
                  '${m.completion}% ${l10n('completed')}',
                  style:
                      const TextStyle(fontSize: 11, color: TpColors.muted),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                VerifiedBadge(l10n),
                const SizedBox(width: 8),
                OnlineDot(online: m.online, l10n: l10n),
                const Spacer(),
                Text(
                  listing.price,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: TpColors.blueDark,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 32,
              child: ElevatedButton(
                onPressed: () => widget.onOpenEscrow(m),
                style: ElevatedButton.styleFrom(
                  backgroundColor: TpColors.blue,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Text(l10n('order'),
                    style: const TextStyle(fontSize: 13)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
