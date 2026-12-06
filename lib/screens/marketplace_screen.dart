import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data.dart';
import '../l10n.dart';
import '../listings_store.dart';
import '../rates.dart';
import '../rates_store.dart';
import '../widgets.dart';
import 'post_listing_screen.dart';

/// Marketplace tab, Binance P2P style.
///
/// The user picks a currency, then Buy or Sell (from the USER's
/// perspective), and sees the agents who posted that currency —
/// sorted by the best rate for the user. Tapping an agent opens an
/// order card with amount / receive / fee / total; only confirming
/// Buy/Sell opens the chat. One listing covers both directions:
/// an agent both buys and sells, at their OWN buy and sell prices
/// (typed directly — TrustPay's reference rate is only a guide).
/// Starts empty; agents post with the button on top.
class MarketplaceScreen extends StatefulWidget {
  final L10n l10n;
  final void Function(Order order) onOpenEscrow;
  const MarketplaceScreen({
    required this.l10n,
    required this.onOpenEscrow,
    super.key,
  });

  @override
  State<MarketplaceScreen> createState() => _MarketplaceScreenState();
}

class _MarketplaceScreenState extends State<MarketplaceScreen> {
  String _currency = 'USD';
  String _direction = 'buy'; // user perspective: buy | sell

  L10n get l10n => widget.l10n;

  @override
  Widget build(BuildContext context) {
    final listings = context.watch<ListingsStore>().listings;
    final rates = context.watch<RatesStore>().rates;
    final rate = rateForCode(rates.rates, _currency);
    final shown = _sortedFor(listings);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: SizedBox(
            width: double.infinity,
            // Tall enough for Myanmar stacked glyphs: at 14px the
            // "တင်ရန်" subscript tail hangs ~10px below the line
            // box, so the old 44px button left only ~3px under it
            // (and system fonts with taller stacks overflowed).
            // 56px keeps the full glyphs inside with room.
            height: 56,
            child: ElevatedButton.icon(
              key: const ValueKey('postListingButton'),
              onPressed: () => _openPostListing(context),
              icon: const Icon(Icons.add, size: 18),
              label: Text(l10n('postListing'),
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      height: kMyLineHeight)),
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
        // Currency selector.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: kRateOrder.map((code) {
                final selected = _currency == code;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (kCurrencyFlags[code] != null)
                          Text(kCurrencyFlags[code]!,
                              style: const TextStyle(fontSize: 13)),
                        if (kCurrencyFlags[code] != null)
                          const SizedBox(width: 4),
                        Text(code,
                            style: const TextStyle(fontSize: 13)),
                      ],
                    ),
                    selected: selected,
                    onSelected: (_) =>
                        setState(() => _currency = code),
                    selectedColor: TpColors.blue,
                    labelStyle: TextStyle(
                        color: selected ? Colors.white : TpColors.text),
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: TpColors.border),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
        // Buy / Sell toggle (user perspective).
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<String>(
              segments: [
                ButtonSegment(
                  value: 'buy',
                  label: Text(l10n('buy'),
                      style: const TextStyle(
                          fontSize: 13, height: kMyLineHeight)),
                ),
                ButtonSegment(
                  value: 'sell',
                  label: Text(l10n('sell'),
                      style: const TextStyle(
                          fontSize: 13, height: kMyLineHeight)),
                ),
              ],
              selected: {_direction},
              onSelectionChanged: (s) =>
                  setState(() => _direction = s.first),
              style: SegmentedButton.styleFrom(
                selectedBackgroundColor: _direction == 'buy'
                    ? TpColors.green.withValues(alpha: 0.15)
                    : TpColors.red.withValues(alpha: 0.12),
                selectedForegroundColor:
                    _direction == 'buy' ? TpColors.green : TpColors.red,
              ),
            ),
          ),
        ),
        Expanded(
          child: shown.isEmpty
              ? _emptyState(context)
              : ListView(
                  children: [
                    const SizedBox(height: 8),
                    ...shown.map((l) => _agentRow(context, l, rate!)),
                    const SizedBox(height: 24),
                  ],
                ),
        ),
      ],
    );
  }

  /// Agents who posted the selected currency, best rate first for
  /// the user: Buy tab = lowest sell price; Sell tab = highest
  /// buy price. Prices are the agents' own stored prices.
  List<Listing> _sortedFor(List<Listing> listings) {
    final shown =
        listings.where((l) => l.currency == _currency).toList();
    if (_direction == 'buy') {
      shown.sort((a, b) => a.sellPrice.compareTo(b.sellPrice));
    } else {
      shown.sort((a, b) => b.buyPrice.compareTo(a.buyPrice));
    }
    return shown;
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

  Future<void> _openOrderSheet(Listing listing) async {
    final order = await showModalBottomSheet<Order>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => _OrderSheet(
        listing: listing,
        direction: _direction,
        l10n: l10n,
      ),
    );
    if (order != null) widget.onOpenEscrow(order);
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
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  height: kMyLineHeight),
            ),
            const SizedBox(height: 4),
            Text(
              l10n('noListingsSub'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 13,
                  color: TpColors.muted,
                  height: kMyLineHeight),
            ),
          ],
        ),
      ),
    );
  }

  /// One agent row: name + New badge, the agent's own price for the
  /// selected direction, limits, and a Buy/Sell chip. Tapping opens
  /// the order card.
  Widget _agentRow(
      BuildContext context, Listing listing, CurrencyRate rate) {
    final isBuy = _direction == 'buy';
    final effective = isBuy ? listing.sellPrice : listing.buyPrice;
    final effectiveText = priceRateText(rate, effective);
    final dirColor = isBuy ? TpColors.green : TpColors.red;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      elevation: 0,
      color: TpColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: TpColors.border),
      ),
      child: InkWell(
        key: ValueKey('agentRow_${listing.id}'),
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openOrderSheet(listing),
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
                      listing.agentName,
                      style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          height: kMyLineHeight),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  NewBadge(l10n),
                  const SizedBox(width: 6),
                  Text(
                    l10n.tradesCount(0),
                    style: const TextStyle(
                        fontSize: 11,
                        color: TpColors.muted,
                        height: kMyLineHeight),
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
                        height: kMyLineHeight,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: dirColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      isBuy ? l10n('buy') : l10n('sell'),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: dirColor,
                        height: kMyLineHeight,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${formatForeign(listing.minAmount)} – '
                '${formatForeign(listing.maxAmount)} ${listing.currency}',
                style: const TextStyle(
                    fontSize: 12,
                    color: TpColors.muted,
                    height: kMyLineHeight),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Order card (bottom sheet): the user enters an amount and sees the
/// live breakdown — what they pay / receive, the 1% fee, and the
/// total — before confirming. Confirming returns the completed
/// [Order]; dismissing returns null.
class _OrderSheet extends StatefulWidget {
  final Listing listing;
  final String direction; // 'buy' | 'sell' from the user's perspective
  final L10n l10n;
  const _OrderSheet({
    required this.listing,
    required this.direction,
    required this.l10n,
  });

  @override
  State<_OrderSheet> createState() => _OrderSheetState();
}

class _OrderSheetState extends State<_OrderSheet> {
  late final TextEditingController _amountController;

  L10n get l10n => widget.l10n;
  Listing get _listing => widget.listing;
  bool get _isBuy => widget.direction == 'buy';

  @override
  void initState() {
    super.initState();
    _amountController =
        TextEditingController(text: formatForeign(_listing.minAmount));
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  /// Amount clamped to the listing's [min, max] range.
  double get _amount {
    final parsed = double.tryParse(_amountController.text.trim());
    if (parsed == null) return _listing.minAmount;
    return parsed.clamp(_listing.minAmount, _listing.maxAmount);
  }

  Order get _order => Order(
        listing: _listing,
        direction: widget.direction,
        amount: _amount,
      );

  @override
  Widget build(BuildContext context) {
    final rate =
        context.watch<RatesStore>().rateFor(_listing.currency);
    if (rate == null) return const SizedBox.shrink();
    final order = _order;
    final base = order.baseMmk(_amount);
    final fee = order.feeMmk(_amount);
    final total = order.totalMmk(_amount);
    final dirColor = _isBuy ? TpColors.green : TpColors.red;
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 12,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: TpColors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              CurrencyChip(_listing.currency),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _listing.agentName,
                  style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      height: kMyLineHeight),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: dirColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  _isBuy ? l10n('buy') : l10n('sell'),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: dirColor,
                    height: kMyLineHeight,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            order.rateText(rate),
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: TpColors.blueDark,
              height: kMyLineHeight,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Text(l10n('amount'),
                  style: const TextStyle(
                      fontSize: 13,
                      color: TpColors.muted,
                      height: kMyLineHeight)),
              const Spacer(),
              SizedBox(
                width: 150,
                child: TextField(
                  key: const ValueKey('orderAmountField'),
                  controller: _amountController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.end,
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w700),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 8),
                    suffixText: _listing.currency,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                  onEditingComplete: () {
                    setState(() {
                      _amountController.text = formatForeign(_amount);
                    });
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${formatForeign(_listing.minAmount)} – '
            '${formatForeign(_listing.maxAmount)} ${_listing.currency}',
            style: const TextStyle(
                fontSize: 11,
                color: TpColors.muted,
                height: kMyLineHeight),
          ),
          const SizedBox(height: 12),
          _moneyRow(
            _isBuy ? l10n('youPay') : l10n('youReceive'),
            '${formatMmk(base)} MMK',
          ),
          _moneyRow(l10n('fee'), '${formatMmk(fee)} MMK'),
          const Divider(height: 16),
          _moneyRow(
            l10n('total'),
            '${formatMmk(total)} MMK',
            bold: true,
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton(
              key: const ValueKey('orderConfirmButton'),
              onPressed: () => Navigator.of(context).pop(order),
              style: ElevatedButton.styleFrom(
                backgroundColor: dirColor,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(
                '${_isBuy ? l10n('buy') : l10n('sell')} ${_listing.currency}',
                style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    height: kMyLineHeight),
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 40,
            child: TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n('cancel'),
                  style: const TextStyle(fontSize: 13)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _moneyRow(String label, String value, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(label,
              style: TextStyle(
                  fontSize: 13,
                  color: bold ? TpColors.text : TpColors.muted,
                  fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
                  height: kMyLineHeight)),
          const Spacer(),
          Text(value,
              style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                  height: kMyLineHeight)),
        ],
      ),
    );
  }
}
