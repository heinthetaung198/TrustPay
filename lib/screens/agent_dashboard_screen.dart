import 'package:cloud_firestore/cloud_firestore.dart'
    show FirebaseException;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data.dart';
import '../l10n.dart';
import '../rates.dart';
import '../rates_store.dart';
import '../services/auth_service.dart';
import '../services/listings_service.dart';
import '../services/listings_store.dart';
import '../services/orders_service.dart';
import '../tp_app_bar.dart';
import '../widgets.dart';

/// Agent Dashboard — approved agents only (admin may also open it
/// from the Admin Panel's "View Agent Dashboard" button). Sections:
/// My Listings (create / edit / pause), Incoming Orders, Earnings
/// (1% fee accounting), Boost (status / request only — NO payment
/// flow in v1; there is no backend field for Boost, so requesting
/// only shows a "coming soon — contact Admin Gary" note).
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
  bool _boostRequested = false;

  L10n get l10n => widget.l10n;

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
    final uid = auth.currentUser?.uid ?? '';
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
        Text(l10n('agentDashboard'),
            style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                height: kMyLineHeight)),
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
        SectionTitle(l10n('incomingOrders')),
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
        myanmar: widget.myanmar,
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
                    '${l10n('sell')} ${formatForeign(listing.sellPrice)} · '
                    '${l10n('buy')} ${formatForeign(listing.buyPrice)}',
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
        agentName:
            auth.currentUser?.displayName ?? existing?.agentName ?? 'Agent',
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
        final orders = snapshot.data ?? const <Order>[];
        if (orders.isEmpty) {
          return _centered(Text(l10n('noIncomingOrders'),
              style: const TextStyle(
                  fontSize: 13,
                  color: TpColors.muted,
                  height: kMyLineHeight)));
        }
        return Column(
          children: orders.map(_orderRow).toList(),
        );
      },
    );
  }

  Widget _orderRow(Order order) {
    final isBuy = order.direction == 'buy';
    return Card(
      key: ValueKey('incomingOrder_${order.id}'),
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
                CurrencyChip(order.currency),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${isBuy ? l10n('buy') : l10n('sell')} '
                    '${formatForeign(order.amount)} ${order.currency}',
                    style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        height: kMyLineHeight),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: TpColors.blueLight,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    order.status,
                    style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: TpColors.blue,
                        height: kMyLineHeight),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${l10n('buyer')}: ${order.buyerId}',
              style: const TextStyle(
                  fontSize: 12,
                  color: TpColors.muted,
                  height: kMyLineHeight),
            ),
            const SizedBox(height: 2),
            Text(
              isBuy
                  ? '${l10n('youPay')}: ${formatMmk(order.payMmk ?? order.totalMmk)} MMK · '
                      '${l10n('fee')}: ${formatMmk(order.feeMmk)} MMK'
                  : '${l10n('exchangeValue')}: ${formatMmk(order.exchangeMmk)} MMK · '
                      '${l10n('fee')}: ${formatMmk(order.feeMmk)} MMK',
              style: const TextStyle(
                  fontSize: 12,
                  color: TpColors.muted,
                  height: kMyLineHeight),
            ),
          ],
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

  /// Boost: status / request only, no payment flow. No backend
  /// field exists for Boost, so the request only records local
  /// intent and shows the "coming soon — contact Admin Gary" note.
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
                onPressed: () =>
                    setState(() => _boostRequested = true),
                style: OutlinedButton.styleFrom(
                  foregroundColor: TpColors.gold,
                  side: const BorderSide(color: TpColors.gold),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: Text(l10n('requestBoost'),
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        height: kMyLineHeight)),
              ),
            ),
            if (_boostRequested) ...[
              const SizedBox(height: 8),
              Text(l10n('boostComingSoon'),
                  style: const TextStyle(
                      fontSize: 12.5,
                      color: TpColors.muted,
                      height: kMyLineHeight)),
            ],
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
  late final TextEditingController _minController;
  late final TextEditingController _maxController;
  late String _currency;
  String? _sellPriceError;
  String? _buyPriceError;
  String? _amountsError;

  L10n get l10n => widget.l10n;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _currency = e?.currency ?? 'USD';
    _sellPriceController = TextEditingController(
        text: e == null ? '' : formatForeign(e.sellPrice));
    _buyPriceController = TextEditingController(
        text: e == null ? '' : formatForeign(e.buyPrice));
    _minController = TextEditingController(
        text: e == null ? '' : formatForeign(e.minAmount));
    _maxController = TextEditingController(
        text: e == null ? '' : formatForeign(e.maxAmount));
  }

  @override
  void dispose() {
    _sellPriceController.dispose();
    _buyPriceController.dispose();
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

  void _save() {
    final sellPrice = _parse(_sellPriceController);
    final buyPrice = _parse(_buyPriceController);
    final min = _parse(_minController);
    final max = _parse(_maxController);
    String? amountsError;
    if (min == null || max == null) {
      amountsError = l10n('enterNumber');
    } else if (min <= 0 || max <= min) {
      amountsError = l10n('invalidAmounts');
    }
    final sellPriceError = _priceError(sellPrice);
    final buyPriceError = _priceError(buyPrice);
    setState(() {
      _sellPriceError = sellPriceError;
      _buyPriceError = buyPriceError;
      _amountsError = amountsError;
    });
    if (sellPriceError != null ||
        buyPriceError != null ||
        amountsError != null) {
      return;
    }
    final existing = widget.existing;
    Navigator.of(context).pop(Listing(
      id: existing?.id ??
          DateTime.now().millisecondsSinceEpoch.toString(),
      agentId: widget.agentId,
      agentName: widget.agentName,
      currency: _currency,
      sellPrice: sellPrice!,
      buyPrice: buyPrice!,
      minAmount: min!,
      maxAmount: max!,
      createdAt: existing?.createdAt ?? DateTime.now(),
      active: existing?.active ?? true,
    ));
  }

  double? get _sellPrice => _parse(_sellPriceController);
  double? get _buyPrice => _parse(_buyPriceController);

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
                    onSelected: (_) => setState(() => _currency = code),
                    selectedColor: TpColors.blue,
                    labelStyle: TextStyle(
                        color: selected ? Colors.white : TpColors.text),
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: TpColors.border),
                  );
                }).toList(),
              ),
            const SizedBox(height: 16),
            _label('${l10n('sellPrice')} (${priceUnit(_currency)})'),
            TextField(
              key: const ValueKey('listingSellPriceField'),
              controller: _sellPriceController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                hintText: rate == null ? null : 'e.g. ${rate.displaySell}',
                errorText: _sellPriceError,
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) {
                // Rebuild so the live preview follows the typing.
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
                hintText: rate == null ? null : 'e.g. ${rate.displayBuy}',
                errorText: _buyPriceError,
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) {
                // Rebuild so the live preview follows the typing.
                setState(() => _buyPriceError = null);
              },
            ),
            const SizedBox(height: 12),
            _livePreview(rate),
            const SizedBox(height: 16),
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
    final sellPrice = _sellPrice;
    final buyPrice = _buyPrice;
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
