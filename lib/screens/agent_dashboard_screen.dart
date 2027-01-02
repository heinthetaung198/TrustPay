import 'package:cloud_firestore/cloud_firestore.dart'
    show FirebaseException;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data.dart';
import '../l10n.dart';
import '../name_screening.dart';
import '../language_scope.dart';
import '../rates.dart';
import '../rates_store.dart';
import '../services/auth_service.dart';
import '../services/listings_service.dart';
import '../services/listings_store.dart';
import '../services/orders_service.dart';
import '../tp_app_bar.dart';
import '../widgets.dart';
import 'boost_chat_screen.dart';
import 'escrow_screen.dart';
import 'orders_screen.dart';

/// Agent Dashboard — approved agents only (admin may also open it
/// from the Admin Panel's "View Agent Dashboard" button). Sections:
/// My Listings (create / edit / pause), Incoming Orders, Earnings
/// (1% fee accounting), Boost (status + Admin chat — NO payment
/// flow in v1; price/payment are agreed with Admin in the
/// Boost chat).
///
/// Shown two ways: embedded (no AppBar, no back control — the
/// Agent tab that used it is gone, but the widget still supports
/// it) and as a PUSHED route from the Admin Panel
/// "View Agent Dashboard" button. [showAppBar] is true only for
/// the pushed usage, where it adds a Scaffold + AppBar whose
/// automatic back arrow pops the route. A back control on a tab
/// root would pop the app, not a screen — so it must never
/// appear there.
class AgentDashboardScreen extends StatefulWidget {
  final L10n l10n;
  final bool showAppBar;

  /// Current language (true = Myanmar) — the shared AppBar's
  /// toggle needs it, and the toggle calls this back.
  final bool myanmar;
  final ValueChanged<bool> onLanguageChanged;

  const AgentDashboardScreen({
    required this.l10n,
    this.showAppBar = false,
    required this.myanmar,
    required this.onLanguageChanged,
    super.key,
  });

  @override
  State<AgentDashboardScreen> createState() => _AgentDashboardScreenState();
}

class _AgentDashboardScreenState extends State<AgentDashboardScreen> {
  L10n get l10n => LanguageScope.l10nOf(context, widget.l10n);

  /// Error snackbar that includes the Firebase error CODE
  /// (e.g. permission-denied, unavailable) when there is one,
  /// so a screenshot from Gary/agent is diagnostic. The code
  /// alone carries no sensitive data.
  SnackBar _errorSnackBar(Object error) {
    final code = error is FirebaseException ? ' (${error.code})' : '';
    return SnackBar(content: Text('${l10n('somethingWentWrong')}$code'));
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService?>();
    final role = auth?.currentRole ?? 'user';
    if (auth == null || !auth.isSignedIn || (role != 'agent' && role != 'admin')) {
      return _maybeScaffold(_accessDenied());
    }
    // Signed in via Firebase always carries a uid; the '' fallback
    // only matters for tests, where the fake auth has no User object
    // (firebase_auth User has no public constructor).
    final uid = auth.uid ?? '';
    final listingsStore = context.watch<ListingsStore?>();
    final ordersService = context.watch<OrdersService?>();
    if (listingsStore == null || ordersService == null) {
      return _maybeScaffold(_centered(Text(l10n('servicesUnavailable'),
          textAlign: TextAlign.center,
          style: const TextStyle(
              fontSize: 13, color: TpColors.muted, height: kMyLineHeight))));
    }
    return _maybeScaffold(ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        // In-content title: the shared TpAppBar keeps the
        // TrustPay brand, so the screen always states its own
        // title here (pushed or embedded alike).
        Row(children: [
          Expanded(
            child: Text(l10n('agentDashboard'),
                style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    height: kMyLineHeight)),
          ),
          if (auth.currentVerified) GreenMark(l10n),
        ]),
        const SizedBox(height: 12),
        SectionTitle(l10n('myListings')),
        _myListings(listingsStore, uid, auth),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          height: 44,
          child: ElevatedButton.icon(
            key: const ValueKey('newListingButton'),
            onPressed: () => _openListingForm(
                context, listingsStore, uid, auth, null),
            icon: const Icon(Icons.add, size: 18),
            label: Text(l10n('newListing'),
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
        _incomingOrders(ordersService, uid),
        SectionTitle(l10n('earnings')),
        _earnings(ordersService, uid),
        SectionTitle(l10n('boost')),
        _boost(),
      ],
    ));
  }

  /// Pushed usage only: a Scaffold + the shared TpAppBar
  /// (TrustPay + language + bell, blue back arrow) around the
  /// content. The tab body (showAppBar false) stays a bare
  /// ListView — a back control on a tab root would pop the app,
  /// not a screen.
  Widget _maybeScaffold(Widget child) {
    if (!widget.showAppBar) return child;
    return Scaffold(
      appBar: TpAppBar(
        l10n: l10n,
        myanmar: l10n.my,
        onLanguageChanged: widget.onLanguageChanged,
      ),
      body: child,
    );
  }

  Widget _myListings(
      ListingsStore store, String uid, AuthService auth) {
    return StreamBuilder<List<Listing>>(
      stream: store.watchMyListings(uid),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _centered(Text(l10n('somethingWentWrong'),
              style: const TextStyle(
                  fontSize: 13,
                  color: TpColors.muted,
                  height: kMyLineHeight)));
        }
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(
              child: Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator()));
        }
        final mine = snapshot.data ?? const <Listing>[];
        if (mine.isEmpty) {
          return _centered(Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n('noMyListings'),
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      height: kMyLineHeight)),
              const SizedBox(height: 4),
              Text(l10n('noMyListingsSub'),
                  style: const TextStyle(
                      fontSize: 12.5,
                      color: TpColors.muted,
                      height: kMyLineHeight)),
            ],
          ));
        }
        return Column(
          children: mine
              .map((l) => _listingRow(l, store, uid, auth))
              .toList(),
        );
      },
    );
  }

  Widget _listingRow(
      Listing listing, ListingsStore store, String uid, AuthService auth) {
    final rate = context.watch<RatesStore>().rateFor(listing.currency);
    return Card(
      key: ValueKey('myListing_${listing.id}'),
      margin: const EdgeInsets.only(bottom: 8),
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
                    '${listing.currency} · '
                    '${l10n('sell')} ${formatForeign(listing.effectiveSellPrice(rate))} · '
                    '${l10n('buy')} ${formatForeign(listing.effectiveBuyPrice(rate))}'
                    '${listing.isFloating ? ' · ${l10n('floatingPrice')}' : ''}',
                    style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        height: kMyLineHeight),
                  ),
                ),
                Text(
                  listing.active ? l10n('active') : l10n('paused'),
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: listing.active ? TpColors.green : TpColors.muted,
                      height: kMyLineHeight),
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
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: ValueKey('editListing_${listing.id}'),
                    onPressed: () => _openListingForm(
                        context, store, uid, auth, listing),
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: Text(l10n('editListing'),
                        style: const TextStyle(
                            fontSize: 13, height: kMyLineHeight)),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    key: ValueKey('toggleListing_${listing.id}'),
                    onPressed: () async {
                      try {
                        await store.setListingActive(
                            listing.id, !listing.active);
                      } catch (e) {
                        if (mounted) {
                          ScaffoldMessenger.of(context)
                              .showSnackBar(_errorSnackBar(e));
                        }
                      }
                    },
                    child: Text(
                        listing.active
                            ? l10n('pauseListing')
                            : l10n('resumeListing'),
                        style: const TextStyle(
                            fontSize: 13, height: kMyLineHeight)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openListingForm(BuildContext context, ListingsStore store,
      String uid, AuthService auth, Listing? existing) async {
    final result = await showModalBottomSheet<Listing>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => _ListingFormSheet(
        l10n: l10n,
        existing: existing,
        agentId: uid,
        // Own name only (displayName ?? 'Agent' (never email)): a
        // legacy typed shop name is NOT carried forward — the
        // rules bind agentName to the agent's own name.
        agentName: ownDisplayName(
            displayName: auth.currentDisplayName,
            fallback: 'Agent'),
      ),
    );
    if (result == null || !context.mounted) return;
    try {
      if (existing == null) {
        await store.addListing(result);
      } else {
        await store.updateListing(result);
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(_errorSnackBar(e));
      }
    }
  }

  Widget _incomingOrders(OrdersService service, String uid) {
    return StreamBuilder<List<Order>>(
      stream: service.watchOrdersForAgent(uid),
      builder: (context, snapshot) {
        // Title lives inside the stream so its red badge can
        // count orders waiting for THIS agent to confirm
        // (pending_agent) — the ones needing action now.
        final pending = (snapshot.data ?? const <Order>[])
            .where((o) => o.status == 'pending_agent')
            .length;
        final title = SectionTitle(l10n('incomingOrders'),
            badgeCount: pending);
        if (snapshot.hasError) {
          return Column(children: [
            title,
            _centered(Text(l10n('somethingWentWrong'),
                style: const TextStyle(
                    fontSize: 13,
                    color: TpColors.muted,
                    height: kMyLineHeight))),
          ]);
        }
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return Column(children: [
            title,
            const Center(
                child: Padding(
                    padding: EdgeInsets.all(16),
                    child: CircularProgressIndicator())),
          ]);
        }
        // Closed orders live in Orders tab > History, not here.
        final orders = openOrders(snapshot.data ?? const <Order>[]);
        if (orders.isEmpty) {
          return Column(children: [
            title,
            _centered(Text(l10n('noIncomingOrders'),
                style: const TextStyle(
                    fontSize: 13,
                    color: TpColors.muted,
                    height: kMyLineHeight))),
          ]);
        }
        return Column(
          children: [title, ...orders.map(_orderRow)],
        );
      },
    );
  }

  /// Tappable: opens this order's escrow chat (buyer + agent +
  /// Admin Gary). Without this the agent could see the order but
  /// had no way into the chat at all.
  Widget _orderRow(Order order) {
    return OrderRow(
      key: ValueKey('incomingOrder_${order.id}'),
      l10n: l10n,
      order: order,
      detail: '${l10n('buyer')}: ${order.buyerId}',
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PushedEscrowScreen(
            l10n: l10n,
            order: order,
            orderId: order.id.isEmpty ? null : order.id,
            myanmar: l10n.my,
            onLanguageChanged: widget.onLanguageChanged,
          ),
        ),
      ),
    );
  }

  /// Earnings: 1% fee accounting, computed client-side from the
  /// agent's orders stream — total fees from completed orders.
  Widget _earnings(OrdersService service, String uid) {
    return StreamBuilder<List<Order>>(
      stream: service.watchOrdersForAgent(uid),
      builder: (context, snapshot) {
        var totalFees = 0;
        var completed = 0;
        if (snapshot.hasData) {
          for (final o in snapshot.data!) {
            if (o.status == 'completed') {
              completed++;
              totalFees += o.feeMmk;
            }
          }
        }
        return Card(
          margin: EdgeInsets.zero,
          elevation: 0,
          color: TpColors.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: TpColors.border),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                _moneyRow(l10n('totalFeesEarned'),
                    '${formatMmk(totalFees)} MMK',
                    bold: true),
                const SizedBox(height: 4),
                _moneyRow(l10n('completedOrdersCount'), '$completed'),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _moneyRow(String label, String value, {bool bold = false}) {
    return Row(
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 13,
                color: bold ? TpColors.text : TpColors.muted,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
                height: kMyLineHeight)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(value,
              textAlign: TextAlign.end,
              style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                  height: kMyLineHeight)),
        ),
      ],
    );
  }

  /// Boost: status + the Boost Admin chat. No payment flow —
  /// price/payment are agreed with Admin in that chat.
  Widget _boost() {
    return Card(
      margin: EdgeInsets.zero,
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
                BoostBadge(l10n),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${l10n('boostStatus')}: ${l10n('boostNotBoosted')}',
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        height: kMyLineHeight),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 40,
              child: OutlinedButton(
                key: const ValueKey('requestBoostButton'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => BoostChatScreen(
                      l10n: l10n,
                      myanmar: l10n.my,
                      onLanguageChanged: widget.onLanguageChanged,
                    ),
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: TpColors.gold,
                  side: const BorderSide(color: TpColors.gold),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: Text(l10n('boostChatButton'),
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        height: kMyLineHeight)),
              ),
            ),
            const SizedBox(height: 8),
            Text(l10n('boostComingSoon'),
                style: const TextStyle(
                    fontSize: 12.5,
                    color: TpColors.muted,
                    height: kMyLineHeight)),
          ],
        ),
      ),
    );
  }

  Widget _accessDenied() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.lock_outline, size: 32, color: TpColors.muted),
            const SizedBox(height: 8),
            Text(l10n('accessDenied'),
                style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    height: kMyLineHeight)),
            const SizedBox(height: 4),
            Text(l10n('accessDeniedSub'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 13,
                    color: TpColors.muted,
                    height: kMyLineHeight)),
          ],
        ),
      ),
    );
  }

  Widget _centered(Widget child) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      child: Center(child: child),
    );
  }
}

/// Create / edit listing form (bottom sheet). Same direct buy/sell
/// pricing as the old public post form — NO margin limit, prices
/// just need to be > 0, max > min > 0. Currency is fixed when
/// editing; the agent picks it only when creating.
class _ListingFormSheet extends StatefulWidget {
  final L10n l10n;
  final Listing? existing;
  final String agentId;
  final String agentName;
  const _ListingFormSheet({
    required this.l10n,
    required this.existing,
    required this.agentId,
    required this.agentName,
  });

  @override
  State<_ListingFormSheet> createState() => _ListingFormSheetState();
}

class _ListingFormSheetState extends State<_ListingFormSheet> {
  late final TextEditingController _sellPriceController;
  late final TextEditingController _buyPriceController;
  late final TextEditingController _priceFloorController;
  late final TextEditingController _priceCeilingController;
  late String _pricingMode;
  late final TextEditingController _minController;
  late final TextEditingController _maxController;
  late String _currency;
  String? _sellPriceError;
  String? _buyPriceError;
  bool _prefilledFloating = false;
  String? _boundsError;
  String? _amountsError;
  // Bounds default to a wide reference-based range (below) until
  // the agent edits them; clearing both = no bounds.
  bool _boundsTouched = false;
  bool _boundsReset = false;

  L10n get l10n => LanguageScope.l10nOf(context, widget.l10n);

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _currency = e?.currency ?? 'USD';
    _sellPriceController = TextEditingController(
        text: e == null ? '' : formatForeign(e.sellPrice));
    _buyPriceController = TextEditingController(
        text: e == null ? '' : formatForeign(e.buyPrice));
    // New listings default to Floating (Gary 2026-12-18) so the
    // price follows the reference rate; existing keep their mode
    // (pre-floating listings read back as fixed).
    _pricingMode = e?.pricingMode ?? 'floating';
    _priceFloorController = TextEditingController(
        text: e?.priceFloor == null ? '' : formatForeign(e!.priceFloor!));
    _priceCeilingController = TextEditingController(
        text: e?.priceCeiling == null
            ? ''
            : formatForeign(e!.priceCeiling!));
    _minController = TextEditingController(
        text: e == null ? '' : formatForeign(e.minAmount));
    _maxController = TextEditingController(
        text: e == null ? '' : formatForeign(e.maxAmount));
  }

  /// Wide default pause bounds in DISPLAY units (THB: baht per
  /// 100,000 MMK; others MMK per unit): 15% below the lower
  /// reference side to 15% above the higher side, so both the
  /// buy and sell price sit well inside. Bounds are compared
  /// against effective prices in these same display units —
  /// never against the raw per-unit rate.
  (double, double)? _defaultBounds(CurrencyRate? rate) {
    if (rate == null) return null;
    final sell = rate.referenceSellPriceValue;
    final buy = rate.referenceBuyPriceValue;
    final low = sell < buy ? sell : buy;
    final high = sell < buy ? buy : sell;
    return (low * 0.85, high * 1.15);
  }

  void _applyDefaultBounds(CurrencyRate? rate) {
    final bounds = _defaultBounds(rate);
    if (bounds == null) return;
    _priceFloorController.text = formatForeign(bounds.$1);
    _priceCeilingController.text = formatForeign(bounds.$2);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Existing floating listing: prefill the price fields from
    // reference + stored margin (agent edits prices, never %).
    final e = widget.existing;
    final rate = context.read<RatesStore>().rateFor(_currency);
    if (!_prefilledFloating && e != null && e.pricingMode == 'floating') {
      if (rate != null) {
        _prefilledFloating = true;
        _sellPriceController.text = formatForeign(
            priceForMargin(e.sellMarginPct, rate.referenceSellPriceValue));
        _buyPriceController.text = formatForeign(
            priceForMargin(e.buyMarginPct, rate.referenceBuyPriceValue));
      }
    }
    if (!_boundsTouched && !_prefilledBounds) {
      _prefilledBounds = true;
      if (e == null) {
        // New listing: sensible wide defaults, agent may clear.
        _applyDefaultBounds(rate);
      } else if (e.pricingMode == 'floating' &&
          ((e.priceFloor != null &&
                  (e.sellPrice < e.priceFloor! ||
                      e.buyPrice < e.priceFloor!)) ||
              (e.priceCeiling != null &&
                  (e.sellPrice > e.priceCeiling! ||
                      e.buyPrice > e.priceCeiling!)))) {
        // Existing listing whose bounds never contained its own
        // prices (e.g. an order amount typed as a price bound):
        // it has been paused since creation. Reset to wide
        // defaults so one Save unpauses it; note shown in form.
        _boundsReset = true;
        _applyDefaultBounds(rate);
      }
    }
  }

  bool _prefilledBounds = false;

  @override
  void dispose() {
    _sellPriceController.dispose();
    _buyPriceController.dispose();
    _priceFloorController.dispose();
    _priceCeilingController.dispose();
    _minController.dispose();
    _maxController.dispose();
    super.dispose();
  }

  // Shared parser: strips commas, rejects NaN/Infinity (which
  // double.tryParse accepts and which fail the Firestore rules).
  double? _parse(TextEditingController c) =>
      ListingsService.parseListingNumber(c.text);

  String? _priceError(double? price) {
    if (price == null) return l10n('enterNumber');
    if (price <= 0) return l10n('priceMustBePositive');
    return null;
  }

  /// Floating price must imply a margin within ±10% of the
  /// reference; error shows the allowed price range.
  String? _floatingPriceError(
      double? price, CurrencyRate? rate, bool sellSide) {
    if (price == null) return l10n('enterNumber');
    if (price <= 0) return l10n('priceMustBePositive');
    if (rate == null) return null;
    final ref =
        sellSide ? rate.referenceSellPriceValue : rate.referenceBuyPriceValue;
    final margin = marginPctForPrice(price, ref);
    if (margin < -10 || margin > 10) {
      return '${l10n('priceAllowedRange')}: '
          '${rate.formatDisplay(ref * 0.9)} – '
          '${rate.formatDisplay(ref * 1.1)}';
    }
    return null;
  }

  void _save() {
    final floating = _pricingMode == 'floating';
    final rate = context.read<RatesStore>().rateFor(_currency);
    // Agent types prices in both modes. Floating: margin is
    // computed from price vs reference and stored; display/order
    // recompute price from margin + live reference.
    final sellPrice = _parse(_sellPriceController);
    final buyPrice = _parse(_buyPriceController);
    final sellMargin = floating && rate != null && sellPrice != null
        ? marginPctForPrice(sellPrice, rate.referenceSellPriceValue)
        : null;
    final buyMargin = floating && rate != null && buyPrice != null
        ? marginPctForPrice(buyPrice, rate.referenceBuyPriceValue)
        : null;
    final min = _parse(_minController);
    final max = _parse(_maxController);
    String? amountsError;
    if (min == null || max == null) {
      amountsError = l10n('enterNumber');
    } else if (min <= 0 || max <= min) {
      amountsError = l10n('invalidAmounts');
    }
    final sellPriceError = floating
        ? _floatingPriceError(sellPrice, rate, true)
        : _priceError(sellPrice);
    final buyPriceError = floating
        ? _floatingPriceError(buyPrice, rate, false)
        : _priceError(buyPrice);
    // Optional floating bounds: blank = no bound that side.
    final priceFloor = floating && _priceFloorController.text.trim().isNotEmpty
        ? _parse(_priceFloorController)
        : null;
    final priceCeiling =
        floating && _priceCeilingController.text.trim().isNotEmpty
            ? _parse(_priceCeilingController)
            : null;
    String? boundsError;
    if (floating &&
        ((_priceFloorController.text.trim().isNotEmpty &&
                (priceFloor == null || priceFloor <= 0)) ||
            (_priceCeilingController.text.trim().isNotEmpty &&
                (priceCeiling == null || priceCeiling <= 0)) ||
            (priceFloor != null &&
                priceCeiling != null &&
                priceFloor >= priceCeiling))) {
      boundsError = l10n('boundsError');
    } else if (floating &&
        sellPrice != null &&
        buyPrice != null &&
        ((priceFloor != null &&
                (sellPrice < priceFloor || buyPrice < priceFloor)) ||
            (priceCeiling != null &&
                (sellPrice > priceCeiling || buyPrice > priceCeiling)))) {
      // Bounds are in the same display unit as the prices and
      // must contain BOTH of them — otherwise the listing is
      // paused from the moment it is saved (Gary 2027-01-02:
      // amount-like bounds paused his THB listing).
      boundsError = l10n('boundsContainError');
    }
    setState(() {
      _sellPriceError = sellPriceError;
      _buyPriceError = buyPriceError;
      _boundsError = boundsError;
      _amountsError = amountsError;
    });
    if (sellPriceError != null ||
        buyPriceError != null ||
        boundsError != null ||
        amountsError != null ||
        sellPrice == null ||
        buyPrice == null) {
      return;
    }
    final existing = widget.existing;
    Navigator.of(context).pop(Listing(
      id: existing?.id ??
          DateTime.now().millisecondsSinceEpoch.toString(),
      agentId: widget.agentId,
      agentName: widget.agentName,
      currency: _currency,
      sellPrice: sellPrice,
      buyPrice: buyPrice,
      pricingMode: _pricingMode,
      // Margin stored to 0.0001% so the typed price round-trips.
      sellMarginPct: ((sellMargin ?? 0) * 10000).round() / 10000,
      buyMarginPct: ((buyMargin ?? 0) * 10000).round() / 10000,
      priceFloor: priceFloor,
      priceCeiling: priceCeiling,
      minAmount: min!,
      maxAmount: max!,
      createdAt: existing?.createdAt ?? DateTime.now(),
      active: existing?.active ?? true,
    ));
  }

  double? get _sellPrice => _parse(_sellPriceController);
  double? get _buyPrice => _parse(_buyPriceController);
  bool _floatingPriceValid(double? price, CurrencyRate? rate, bool sellSide) {
    if (price == null || price <= 0) return false;
    if (rate == null) return true;
    final ref =
        sellSide ? rate.referenceSellPriceValue : rate.referenceBuyPriceValue;
    final m = marginPctForPrice(price, ref);
    return m >= -10 && m <= 10;
  }

  double? _effectiveSell(CurrencyRate? rate) =>
      _pricingMode == 'floating' && !_floatingPriceValid(_sellPrice, rate, true)
          ? null
          : _sellPrice;
  double? _effectiveBuy(CurrencyRate? rate) =>
      _pricingMode == 'floating' &&
              !_floatingPriceValid(_buyPrice, rate, false)
          ? null
          : _buyPrice;

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    // Live reference rate (guide only) for the price hints and
    // the preview — the store starts with demo rates and swaps
    // in the live file, so rateFor always has a value.
    final rate = context.watch<RatesStore>().rateFor(_currency);
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 12,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      // Scrollable: with the preview the sheet is tall, and with
      // the keyboard open it no longer fits — without scrolling
      // the save button was cut off. The sheet sizes to content
      // up to the screen height and scrolls beyond it.
      child: SingleChildScrollView(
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
                Expanded(
                  child: Text(
                    editing ? l10n('editListing') : l10n('newListing'),
                    style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        height: kMyLineHeight),
                  ),
                ),
                // Bottom sheets have no AppBar back arrow — an
                // explicit close affordance so the agent can dismiss
                // the form without saving. Blue, like the AppBar
                // back arrows elsewhere in the app.
                IconButton(
                  key: const ValueKey('listingFormCloseButton'),
                  icon: const Icon(Icons.close, color: TpColors.blue),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _label(l10n('currency')),
            if (editing)
              Text(_currency,
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      height: kMyLineHeight))
            else
              Wrap(
                spacing: 8,
                children: kRateOrder.map((code) {
                  final selected = _currency == code;
                  return ChoiceChip(
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (kCurrencyFlags[code] != null)
                          Text(kCurrencyFlags[code]!,
                              style: const TextStyle(fontSize: 13)),
                        if (kCurrencyFlags[code] != null)
                          const SizedBox(width: 4),
                        Text(code, style: const TextStyle(fontSize: 13)),
                      ],
                    ),
                    selected: selected,
                    onSelected: (_) => setState(() {
                      _currency = code;
                      if (_pricingMode == 'floating') {
                        _sellPriceController.clear();
                        _buyPriceController.clear();
                        _sellPriceError = null;
                        _buyPriceError = null;
                        // Untouched bounds follow the currency's
                        // display unit (THB lakh vs per-unit).
                        if (!_boundsTouched) {
                          _applyDefaultBounds(
                              context.read<RatesStore>().rateFor(code));
                        }
                      }
                    }),
                    selectedColor: TpColors.blue,
                    labelStyle: TextStyle(
                        color: selected ? Colors.white : TpColors.text),
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: TpColors.border),
                  );
                }).toList(),
              ),
            const SizedBox(height: 16),
            _label(l10n('pricingMode')),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<String>(
                key: const ValueKey('pricingModeToggle'),
                segments: [
                  ButtonSegment(
                    value: 'floating',
                    label: Text(l10n('floatingPrice'),
                        style: const TextStyle(
                            fontSize: 12.5, height: kMyLineHeight)),
                  ),
                  ButtonSegment(
                    value: 'fixed',
                    label: Text(l10n('fixedPrice'),
                        style: const TextStyle(
                            fontSize: 12.5, height: kMyLineHeight)),
                  ),
                ],
                selected: {_pricingMode},
                onSelectionChanged: (s) =>
                    setState(() => _pricingMode = s.first),
                style: SegmentedButton.styleFrom(
                  selectedBackgroundColor:
                      TpColors.blue.withValues(alpha: 0.14),
                  selectedForegroundColor: TpColors.blue,
                ),
              ),
            ),
            if (_pricingMode == 'floating') ...[
              const SizedBox(height: 8),
              Text(l10n('floatingNote'),
                  style: const TextStyle(
                      fontSize: 12,
                      color: TpColors.muted,
                      height: kMyLineHeight)),
              const SizedBox(height: 6),
              Text(l10n('floatingPriceHelp'),
                  style: const TextStyle(
                      fontSize: 12,
                      color: TpColors.muted,
                      height: kMyLineHeight)),
              const SizedBox(height: 16),
              _label('${l10n('sellPrice')} (${priceUnit(_currency)})'),
              TextField(
                key: const ValueKey('listingSellPriceField'),
                controller: _sellPriceController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  hintText: rate == null
                      ? null
                      : 'e.g. ${rate.referenceSellPriceHint}',
                  errorText: _sellPriceError,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() => _sellPriceError =
                    (_sellPrice != null &&
                            !_floatingPriceValid(_sellPrice, rate, true))
                        ? _floatingPriceError(_sellPrice, rate, true)
                        : null),
              ),
              const SizedBox(height: 16),
              _label('${l10n('buyPrice')} (${priceUnit(_currency)})'),
              TextField(
                key: const ValueKey('listingBuyPriceField'),
                controller: _buyPriceController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  hintText: rate == null
                      ? null
                      : 'e.g. ${rate.referenceBuyPriceHint}',
                  errorText: _buyPriceError,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() => _buyPriceError =
                    (_buyPrice != null &&
                            !_floatingPriceValid(_buyPrice, rate, false))
                        ? _floatingPriceError(_buyPrice, rate, false)
                        : null),
              ),
              const SizedBox(height: 16),
              _label(l10n('priceRangeTitle')),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _label('${l10n('priceFloor')} (${priceUnit(_currency)})'),
                        TextField(
                          key: const ValueKey('listingPriceFloorField'),
                          controller: _priceFloorController,
                          keyboardType:
                              const TextInputType.numberWithOptions(
                                  decimal: true),
                          decoration: const InputDecoration(
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => setState(() {
                            _boundsTouched = true;
                            _boundsError = null;
                          }),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _label(
                            '${l10n('priceCeiling')} (${priceUnit(_currency)})'),
                        TextField(
                          key: const ValueKey('listingPriceCeilingField'),
                          controller: _priceCeilingController,
                          keyboardType:
                              const TextInputType.numberWithOptions(
                                  decimal: true),
                          decoration: const InputDecoration(
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => setState(() {
                            _boundsTouched = true;
                            _boundsError = null;
                          }),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                _boundsError ??
                    (_boundsReset
                        ? l10n('boundsResetNote')
                        : l10n('boundsNote')),
                style: TextStyle(
                    fontSize: 12,
                    color: _boundsError == null
                        ? TpColors.muted
                        : TpColors.red,
                    height: kMyLineHeight),
              ),
            ] else ...[
              const SizedBox(height: 16),
              _label('${l10n('sellPrice')} (${priceUnit(_currency)})'),
              TextField(
                key: const ValueKey('listingSellPriceField'),
                controller: _sellPriceController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  hintText: rate == null
                      ? null
                      : 'e.g. ${rate.referenceSellPriceHint}',
                  errorText: _sellPriceError,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) {
                  setState(() => _sellPriceError = null);
                },
              ),
              const SizedBox(height: 16),
              _label('${l10n('buyPrice')} (${priceUnit(_currency)})'),
              TextField(
                key: const ValueKey('listingBuyPriceField'),
                controller: _buyPriceController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  hintText: rate == null
                      ? null
                      : 'e.g. ${rate.referenceBuyPriceHint}',
                  errorText: _buyPriceError,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) {
                  setState(() => _buyPriceError = null);
                },
              ),
            ],
            const SizedBox(height: 12),
            _livePreview(rate),
            const SizedBox(height: 16),
            _label(l10n('amountRangeTitle')),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _label(l10n('minAmount')),
                      TextField(
                        key: const ValueKey('listingMinAmountField'),
                        controller: _minController,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (_) {
                          setState(() => _amountsError = null);
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _label(l10n('maxAmount')),
                      TextField(
                        key: const ValueKey('listingMaxAmountField'),
                        controller: _maxController,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (_) {
                          setState(() => _amountsError = null);
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text('${l10n('amountNote')} ($_currency)',
                style: const TextStyle(
                    fontSize: 12,
                    color: TpColors.muted,
                    height: kMyLineHeight)),
            if (_amountsError != null) ...[
              const SizedBox(height: 6),
              Text(_amountsError!,
                  style: const TextStyle(
                      fontSize: 12,
                      color: TpColors.red,
                      height: kMyLineHeight)),
            ],
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: ElevatedButton(
                key: const ValueKey('saveListingButton'),
                onPressed: _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: TpColors.blue,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: Text(l10n('saveListing'),
                    style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        height: kMyLineHeight)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Live preview, updating as the agent types and when the live
  /// rates load: the reference rate (guide only), and the agent's
  /// two own prices in user terms — what buyers pay them, and what
  /// sellers get from them. This is the content of the earlier
  /// full-screen post form; the sheet had lost it entirely, which
  /// is why it looked blank.
  Widget _livePreview(CurrencyRate? rate) {
    final sellPrice = _effectiveSell(rate);
    final buyPrice = _effectiveBuy(rate);
    String display(double value) =>
        '${rate?.baseLabel ?? ''} ${rate?.formatDisplay(value) ?? value}'
        '${rate?.code == 'THB' ? '' : ' MMK'}';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: TpColors.blueLight.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: TpColors.blue.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _previewRow(
            l10n('referenceRate'),
            rate == null
                ? '—'
                : '${l10n('buy')} ${rate.displayBuy} · '
                    '${l10n('sell')} ${rate.displaySell}',
          ),
          const SizedBox(height: 4),
          Text(
            l10n('referenceGuide'),
            style: const TextStyle(
                fontSize: 11.5,
                color: TpColors.muted,
                height: kMyLineHeight),
          ),
          if (_pricingMode == 'floating' &&
              (!_floatingPriceValid(_sellPrice, rate, true) ||
                  !_floatingPriceValid(_buyPrice, rate, false))) ...[
            const SizedBox(height: 6),
            Text(l10n('floatingPreviewInvalid'),
                style: const TextStyle(
                    fontSize: 12,
                    color: TpColors.red,
                    height: kMyLineHeight)),
          ],
          const Divider(height: 14),
          _previewRow(
            l10n('buyersPayYou'),
            sellPrice == null || sellPrice <= 0 || rate == null
                ? '—'
                : display(sellPrice),
            bold: true,
            valueColor: TpColors.green,
          ),
          const SizedBox(height: 6),
          _previewRow(
            l10n('sellersGetFromYou'),
            buyPrice == null || buyPrice <= 0 || rate == null
                ? '—'
                : display(buyPrice),
            bold: true,
            valueColor: TpColors.green,
          ),
        ],
      ),
    );
  }

  /// Preview row: label on top, value below it — never side by
  /// side with an ellipsis. The long Myanmar labels left no room
  /// for the value, so a Row would clip it at phone width.
  /// A number is never cut mid-digit: the value wraps instead.
  Widget _previewRow(String label, String value,
      {bool bold = false, Color? valueColor}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 13,
                height: kMyLineHeight,
                color: bold ? TpColors.text : TpColors.muted,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 13.5,
            height: kMyLineHeight,
            fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
            color: valueColor ?? TpColors.text,
          ),
        ),
      ],
    );
  }

  Widget _label(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(text,
          style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              height: kMyLineHeight)),
    );
  }
}
