import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data.dart';
import '../l10n.dart';
import '../language_scope.dart';
import '../rates.dart';
import '../rates_store.dart';
import '../services/auth_service.dart';
import '../services/listings_store.dart';
import '../widgets.dart';
import 'account_market_screen.dart';
import 'agent_apply_intro_screen.dart';

/// Marketplace tab, Binance P2P style.
///
/// The user picks a currency, then Buy or Sell (from the USER's
/// perspective), and sees the agents who posted that currency —
/// sorted by the best rate for the user. Tapping an agent opens an
/// order card with amount / receive / fee / total; only confirming
/// Buy/Sell opens the chat. One listing covers both directions:
/// an agent both buys and sells, at their OWN buy and sell prices
/// (typed directly — TrustPay's reference rate is only a guide).
/// Starts empty; agents post from their dashboard (Profile menu).
class MarketplaceScreen extends StatefulWidget {
  final L10n l10n;
  final void Function(Order order) onOpenEscrow;

  /// Sub-tab: 'money' | 'monetized' | 'game' (Gary 2026-12-17).
  /// Controlled by the shell so Home category cards land on the
  /// right sub-tab.
  final String section;
  final ValueChanged<String>? onSectionChanged;

  /// Current language (true = Myanmar) — passed through to the
  /// agent-apply intro this screen pushes (its AppBar toggle
  /// needs it, and the toggle calls this back).
  final bool myanmar;
  final ValueChanged<bool> onLanguageChanged;

  const MarketplaceScreen({
    required this.l10n,
    required this.onOpenEscrow,
    required this.myanmar,
    required this.onLanguageChanged,
    this.section = 'money',
    this.onSectionChanged,
    super.key,
  });

  @override
  State<MarketplaceScreen> createState() => _MarketplaceScreenState();
}

class _MarketplaceScreenState extends State<MarketplaceScreen> {
  String _currency = 'USD';
  String _direction = 'buy'; // user perspective: buy | sell

  L10n get l10n => LanguageScope.l10nOf(context, widget.l10n);

  @override
  Widget build(BuildContext context) {
    final section = widget.section;
    return Column(
      children: [
        // Three sub-tabs (Gary 2026-12-17): money transfer,
        // monetization accounts, game accounts.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<String>(
              key: const ValueKey('marketplaceSectionTabs'),
              segments: [
                ButtonSegment(
                  value: 'money',
                  icon: const Icon(Icons.swap_horiz, size: 15),
                  label: Text(l10n('moneyTransfer'),
                      style: const TextStyle(
                          fontSize: 11.5, height: kMyLineHeight)),
                ),
                ButtonSegment(
                  value: 'monetized',
                  icon: const Icon(Icons.monetization_on, size: 15),
                  label: Text(l10n('monetization'),
                      style: const TextStyle(
                          fontSize: 11.5, height: kMyLineHeight)),
                ),
                ButtonSegment(
                  value: 'game',
                  icon: const Icon(Icons.sports_esports, size: 15),
                  label: Text(l10n('gameAccountTab'),
                      style: const TextStyle(
                          fontSize: 11.5, height: kMyLineHeight)),
                ),
              ],
              selected: {section},
              onSelectionChanged: (s) =>
                  widget.onSectionChanged?.call(s.first),
              style: SegmentedButton.styleFrom(
                selectedBackgroundColor:
                    TpColors.blue.withValues(alpha: 0.14),
                selectedForegroundColor: TpColors.blue,
                padding: const EdgeInsets.symmetric(horizontal: 4),
              ),
            ),
          ),
        ),
        Expanded(
          child: section == 'money'
              ? _moneyMarket(context)
              : AccountMarketScreen(
                  key: ValueKey('accountSection_$section'),
                  l10n: l10n,
                  myanmar: l10n.my,
                  onLanguageChanged: widget.onLanguageChanged,
                  onOpenEscrow: widget.onOpenEscrow,
                  initialCategory: section,
                  embedded: true,
                ),
        ),
      ],
    );
  }

  /// Money-transfer marketplace: currency + Buy/Sell + agents.
  Widget _moneyMarket(BuildContext context) {
    final listings = context.watch<ListingsStore>().listings;
    final ratesStore = context.watch<RatesStore>();
    final rates = ratesStore.rates;
    final rate = rateForCode(rates.rates, _currency);
    final shown = _sortedFor(listings, rate);
    final actionButton = _roleActionButton(context);
    return Column(
      children: [
        // Role-aware action instead of the old public post button
        // (removed: only approved agents post, from their dashboard).
        // Agents/admins get no button here — they reach the
        // dashboard via the Profile menu (admin: Admin Panel's
        // "View Agent Dashboard"). Signed-in non-agent -> apply to be an
        // agent; signed out -> sign-in prompt.
        if (actionButton != null)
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
              child: actionButton,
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
                    ...shown.map((l) => _agentRow(context, l, rate!, ratesStore)),
                    const SizedBox(height: 24),
                  ],
                ),
        ),
      ],
    );
  }

  /// Agents who posted the selected currency, best EFFECTIVE
  /// price first for the user (floating listings price off the
  /// current reference). Per-unit currencies: Buy = lowest sell
  /// price, Sell = highest buy price. THB lakh is inverted
  /// (baht per 100,000 MMK): Buy = MOST baht received (highest
  /// sell price), Sell = FEWEST baht given (lowest buy price).
  List<Listing> _sortedFor(List<Listing> listings, CurrencyRate? rate) {
    final shown =
        listings.where((l) => l.currency == _currency).toList();
    // Paused floating listings sink below orderable ones.
    final ratesStore = context.read<RatesStore>();
    bool paused(Listing l) =>
        l.floatingPauseReason(rate,
            referenceStale: ratesStore.referenceStale,
            referenceJumped: ratesStore.referenceJumped(l.currency)) !=
        null;
    final thb = _currency == 'THB';
    int priceCompare(Listing a, Listing b) {
      if (_direction == 'buy') {
        return thb
            ? b.effectiveSellPrice(rate).compareTo(a.effectiveSellPrice(rate))
            : a.effectiveSellPrice(rate).compareTo(b.effectiveSellPrice(rate));
      }
      return thb
          ? a.effectiveBuyPrice(rate).compareTo(b.effectiveBuyPrice(rate))
          : b.effectiveBuyPrice(rate).compareTo(a.effectiveBuyPrice(rate));
    }

    shown.sort((a, b) {
      final byPaused =
          (paused(a) ? 1 : 0).compareTo(paused(b) ? 1 : 0);
      return byPaused != 0 ? byPaused : priceCompare(a, b);
    });
    return shown;
  }

  String _pauseLabel(String? reason) => switch (reason) {
        'stale' => l10n('listingPausedStale'),
        'jump' => l10n('listingPausedJump'),
        _ => l10n('listingPausedBounds'),
      };

  /// The top action button, by role — null when there is none.
  /// The public "+ Listing တင်ရန်" button is gone: only approved
  /// agents post listings, from their dashboard (Profile menu).
  /// Agents/admins get no button here: the "Agent Dashboard"
  /// button was removed 2026-12-07 as redundant with the Profile
  /// menu entry. Auth is read nullable so the Marketplace still renders
  /// if the auth provider is not wired yet.
  Widget? _roleActionButton(BuildContext context) {
    final auth = context.watch<AuthService?>();
    final signedIn = auth != null && auth.isSignedIn;
    final isAgentOrAdmin = auth != null &&
        auth.isSignedIn &&
        (auth.currentRole == 'agent' || auth.currentRole == 'admin');
    // Agents/admins reach the dashboard via the Profile menu.
    if (isAgentOrAdmin) return null;
    if (signedIn) {
      return OutlinedButton.icon(
        key: const ValueKey('applyAgentButton'),
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => AgentApplyIntroScreen(
                l10n: l10n,
                myanmar: l10n.my,
                onLanguageChanged: widget.onLanguageChanged),
          ),
        ),
        icon: const Icon(Icons.person_add_outlined, size: 18),
        label: Text(l10n('applyToBeAgent'),
            style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                height: kMyLineHeight)),
        style: OutlinedButton.styleFrom(
          foregroundColor: TpColors.blue,
          side: const BorderSide(color: TpColors.blue),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
    }
    return GoogleSignInButton(
      key: const ValueKey('marketplaceSignInButton'),
      label: l10n('signInWithGoogle'),
      onPressed: () async {
        if (auth == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n('servicesUnavailable'))),
          );
          return;
        }
        try {
          await auth.signInWithGoogle();
        } catch (_) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(l10n('somethingWentWrong'))),
            );
          }
        }
      },
    );
  }

  Future<void> _openOrderSheet(Listing listing) async {
    // Order gate: an order is a Firestore document owned by the
    // signed-in buyer, and the rules reject agentId == buyerId.
    // Block both cases here with a clear message instead of
    // landing the user in a local-only chat that the agent and
    // Admin Gary can never see.
    AuthService? auth;
    try {
      auth = context.read<AuthService?>();
    } catch (_) {
      auth = null;
    }
    if (auth == null || !auth.isSignedIn) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n('signInToOrder'))),
      );
      return;
    }
    if (auth.uid != null && auth.uid == listing.agentId) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n('cannotOrderOwnListing'))),
      );
      return;
    }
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
  Widget _agentRow(BuildContext context, Listing listing,
      CurrencyRate rate, RatesStore ratesStore) {
    // Floating guardrails: bounds / stale / jump pause — shown
    // but not orderable until the reference is back in range.
    final pauseReason = listing.floatingPauseReason(
      rate,
      referenceStale: ratesStore.referenceStale,
      referenceJumped: ratesStore.referenceJumped(listing.currency),
    );
    final paused = pauseReason != null;
    final isBuy = _direction == 'buy';
    final effective = isBuy
        ? listing.effectiveSellPrice(rate)
        : listing.effectiveBuyPrice(rate);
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
        onTap: paused
            ? () => ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(_pauseLabel(pauseReason))))
            : () => _openOrderSheet(listing),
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
                  // The price takes the FULL remaining width. The old
                  // Flexible + Spacer split gave it only half, so
                  // THB's "100,000 MMK = ฿630" clipped to
                  // "100,000 MMK = ฿6…" on the Sell tab (Gary's
                  // report). No ellipsis — a value wraps instead of
                  // being cut mid-digit.
                  Expanded(
                    child: Text(
                      effectiveText,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: TpColors.blueDark,
                        height: kMyLineHeight,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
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
                '${formatForeign(listing.maxAmount)} ${listing.currency}'
                '${listing.isFloating ? ' · ${l10n('floatingPrice')}' : ''}',
                style: const TextStyle(
                    fontSize: 12,
                    color: TpColors.muted,
                    height: kMyLineHeight),
              ),
              if (paused) ...[
                const SizedBox(height: 4),
                Text(
                  _pauseLabel(pauseReason),
                  key: ValueKey('listingPaused_${listing.id}'),
                  style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: TpColors.red,
                      height: kMyLineHeight),
                ),
              ],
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
  // Sell uses the foreign-amount field; Buy uses the MMK-pay
  // field (the user types the MMK they want to spend, and the
  // foreign they receive is computed from it).
  late final TextEditingController _amountController;
  late final TextEditingController _payController;

  L10n get l10n => LanguageScope.l10nOf(context, widget.l10n);
  Listing get _listing => widget.listing;
  bool get _isBuy => widget.direction == 'buy';

  /// Listing with effective prices baked in at the CURRENT
  /// reference — recomputed on every build, so the price the
  /// user confirms is the price locked into the order.
  Listing _effectiveListing(CurrencyRate? rate) =>
      _listing.withEffectivePrices(rate);

  @override
  void initState() {
    super.initState();
    _amountController =
        TextEditingController(text: formatForeign(_listing.minAmount));
    _payController = TextEditingController(
        text: formatMmk(_minPayMmkFor(_listing)));
  }

  @override
  void dispose() {
    _amountController.dispose();
    _payController.dispose();
    super.dispose();
  }

  /// MMK per 1 unit of foreign currency at the agent's SELL price
  /// (what a buyer pays per unit).
  double _buyUnitMmkFor(Listing listing) =>
      mmkPerUnit(listing.currency, listing.sellPrice);

  /// Buy pay range in MMK, converted from the listing's foreign
  /// min/max: the pay must buy at least minForeign and at most
  /// maxForeign worth (pay / 1.01 / rate).
  int _minPayMmkFor(Listing listing) =>
      (listing.minAmount * _buyUnitMmkFor(listing) * 1.01).ceil();
  int _maxPayMmkFor(Listing listing) =>
      (listing.maxAmount * _buyUnitMmkFor(listing) * 1.01).floor();

  /// The typed MMK pay, or null when the field is not a number.
  /// Commas from the formatted display are stripped first.
  int? get _payParsed {
    final text = _payController.text.replaceAll(RegExp(r'[, ]'), '').trim();
    if (text.isEmpty) return null;
    final parsed = double.tryParse(text);
    if (parsed == null) return null;
    return parsed.round();
  }

  /// Buy pay validation: a number inside [min, max] MMK.
  String? _payErrorFor(Listing listing) {
    final pay = _payParsed;
    if (pay == null) return l10n('enterNumber');
    if (pay < _minPayMmkFor(listing) || pay > _maxPayMmkFor(listing)) {
      return l10n.payRangeError(formatMmk(_minPayMmkFor(listing)),
          formatMmk(_maxPayMmkFor(listing)));
    }
    return null;
  }

  /// The typed foreign amount, or null when the field is not a
  /// number. Commas from the live thousands-separator formatter
  /// are stripped first, so "1,000" still parses to 1000.
  /// Sell only. This does NOT clamp: the summary must show what
  /// the user actually typed — the old code silently clamped to
  /// [min, max], so typing 100,000 on a max-10,000 listing
  /// computed the summary as 10,000 while the field still showed
  /// 100,000. An out-of-range amount is an error instead
  /// (see [_amountError]).
  double? get _amountParsed {
    return double.tryParse(
        _amountController.text.replaceAll(',', '').trim());
  }

  /// Sell amount validation: a number inside [min, max].
  /// Mirrors the Buy side's [_payError].
  String? get _amountError {
    final amount = _amountParsed;
    if (amount == null) return l10n('enterNumber');
    if (amount < _listing.minAmount || amount > _listing.maxAmount) {
      return l10n.amountRangeError(
        formatForeign(_listing.minAmount),
        formatForeign(_listing.maxAmount),
        _listing.currency,
      );
    }
    return null;
  }

  /// The typed Sell amount for the summary: the raw typed value,
  /// or the minimum for display when the field is not a number.
  /// The confirm button stays disabled until [_amountError] is
  /// null, so an out-of-range amount can never create an order.
  double get _amount => _amountParsed ?? _listing.minAmount;

  /// The order for the typed values. Buy carries the MMK pay
  /// (the foreign amount is derived from it: pay / 1.01 / rate),
  /// so the card and the escrow screen show the same numbers.
  /// An unparseable pay falls back to the minimum for display;
  /// the confirm button stays disabled until it is valid.
  Order _orderFor(Listing listing) {
    if (_isBuy) {
      final pay = _payParsed ?? _minPayMmkFor(listing);
      final exchange = (pay / 1.01).round();
      return Order(
        listing: listing,
        direction: 'buy',
        amount: exchange / _buyUnitMmkFor(listing),
        payMmk: pay,
      );
    }
    return Order(
      listing: listing,
      direction: 'sell',
      amount: _amount,
    );
  }

  @override
  Widget build(BuildContext context) {
    final rate =
        context.watch<RatesStore>().rateFor(_listing.currency);
    if (rate == null) return const SizedBox.shrink();
    final effectiveListing = _effectiveListing(rate);
    final payError = _payErrorFor(effectiveListing);
    final order = _orderFor(effectiveListing);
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
          if (_isBuy) ...[
            ..._buyInput(effectiveListing, payError),
            const SizedBox(height: 12),
            _moneyRow(
              l10n('youPay'),
              '${formatMmk(order.payMmk ?? order.totalMmkValue)} MMK',
            ),
            _moneyRow(
              l10n('exchangeValue'),
              '${formatMmk(order.exchangeMmk)} MMK',
            ),
            _moneyRow(
              l10n('fee'),
              '${formatMmk(order.feeMmkValue)} MMK',
            ),
            const Divider(height: 16),
            _moneyRow(
              l10n('youReceive'),
              '${formatForeign(order.receiveForeign)} ${_listing.currency} '
              '(${l10n.worthMmk(formatMmk(order.exchangeMmk))})',
              bold: true,
            ),
            if (payError == null) ...[
              const SizedBox(height: 10),
              _grossUpHint(order),
            ],
          ] else ...[
            ..._sellInput(),
            const SizedBox(height: 12),
            // The gross line is the EXCHANGE VALUE, not what the
            // user receives — the old "သင် ရရှိမည်" label showed
            // this pre-fee amount and looked like the payout.
            // The net total below is what they actually receive.
            _moneyRow(
              l10n('exchangeValue'),
              '${formatMmk(order.exchangeMmk)} MMK',
            ),
            _moneyRow(
              l10n('fee'),
              '${formatMmk(order.feeMmkValue)} MMK',
            ),
            const Divider(height: 16),
            _moneyRow(
              l10n('totalYouWillReceive'),
              '${formatMmk(order.totalMmkValue)} MMK',
              bold: true,
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton(
              key: const ValueKey('orderConfirmButton'),
              // Disabled while the amount is out of range (or not a
              // number) — Buy checks the MMK pay, Sell checks the
              // foreign amount; the error is shown above.
              onPressed: (_isBuy && payError != null) ||
                      (!_isBuy && _amountError != null)
                  ? null
                  : () => Navigator.of(context).pop(order),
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

  /// Buy input: the MMK the user wants to PAY. Buy means buying
  /// foreign currency, so the box takes MMK — the user no longer
  /// has to convert their MMK into foreign in their head. The
  /// range under it is the listing's foreign min/max converted
  /// to MMK; an out-of-range value shows an error and disables
  /// the confirm button.
  List<Widget> _buyInput(Listing listing, String? payError) {
    return [
      Row(
        children: [
          Text(l10n('payAmountMmk'),
              style: const TextStyle(
                  fontSize: 13,
                  color: TpColors.muted,
                  height: kMyLineHeight)),
          const Spacer(),
          SizedBox(
            width: 150,
            child: TextField(
              key: const ValueKey('orderPayMmkField'),
              controller: _payController,
              keyboardType: TextInputType.number,
              inputFormatters: [ThousandsSeparatorFormatter()],
              textAlign: TextAlign.end,
              style: const TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w700),
              decoration: const InputDecoration(
                isDense: true,
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                suffixText: 'MMK',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
              onEditingComplete: () {
                setState(() {
                  final pay = _payParsed;
                  if (pay != null) _payController.text = formatMmk(pay);
                });
              },
            ),
          ),
        ],
      ),
      const SizedBox(height: 4),
      Text(
        l10n.mmkRange(formatMmk(_minPayMmkFor(listing)),
            formatMmk(_maxPayMmkFor(listing))),
        style: const TextStyle(
            fontSize: 11,
            color: TpColors.muted,
            height: kMyLineHeight),
      ),
      if (payError != null) ...[
        const SizedBox(height: 4),
        Text(
          payError,
          style: const TextStyle(
              fontSize: 12, color: TpColors.red, height: kMyLineHeight),
        ),
      ],
    ];
  }

  /// Sell input: the foreign amount the user wants to sell
  /// (the seller already holds the foreign currency). An
  /// out-of-range value shows an error and disables the confirm
  /// button — mirroring the Buy side — instead of being quietly
  /// computed as the clamped amount.
  List<Widget> _sellInput() {
    return [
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
              inputFormatters: [ThousandsSeparatorFormatter()],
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
      if (_amountError != null) ...[
        const SizedBox(height: 4),
        Text(
          _amountError!,
          style: const TextStyle(
              fontSize: 12, color: TpColors.red, height: kMyLineHeight),
        ),
      ],
    ];
  }

  /// Amber gross-up hint under the Buy breakdown: paying [pay]
  /// MMK exchanges exactly that much, so to get a full [pay]
  /// MMK worth the user must transfer pay x 1.01.
  Widget _grossUpHint(Order order) {
    final pay = order.payMmk ?? order.totalMmkValue;
    final transfer = (pay * 1.01).round();
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: TpColors.goldLight,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.warning_amber_outlined,
              size: 16, color: TpColors.gold),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              l10n.grossUpHint(formatMmk(pay), formatMmk(transfer)),
              style: const TextStyle(
                  fontSize: 12.5,
                  color: TpColors.text,
                  height: kMyLineHeight),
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
          const SizedBox(width: 8),
          // The value takes the remaining width and wraps instead
          // of overflowing: the "You receive" line is long
          // ("18.51 USD (≈ 99,010 MMK worth)") and must never
          // clip or push the row off the screen.
          Expanded(
            child: Text(value,
                textAlign: TextAlign.end,
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                    height: kMyLineHeight)),
          ),
        ],
      ),
    );
  }
}
