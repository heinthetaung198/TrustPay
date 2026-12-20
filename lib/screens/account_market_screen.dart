import 'package:cloud_firestore/cloud_firestore.dart'
    show FirebaseException;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data.dart';
import '../l10n.dart';
import '../name_screening.dart';
import '../language_scope.dart';
import '../services/account_listings_service.dart';
import '../services/auth_service.dart';
import '../tp_app_bar.dart';
import '../widgets.dart';

/// Account Market: game accounts + monetized accounts
/// (Gary 2026-12-17, hybrid model). Anyone signed in can sell —
/// listings publish directly, no admin approval; the admin can
/// delete any listing. Verified badge = seller was an approved
/// agent/admin when they posted. Buying opens the same escrow
/// chat as money trades (Buyer / Seller / Admin Gary, 1% fee):
/// the order lands via [onOpenEscrow], which reserves the
/// listing + creates the order server-side (reserveAccountOrder
/// function — no client reserve write).
class AccountMarketScreen extends StatefulWidget {
  final L10n l10n;
  final bool myanmar;
  final ValueChanged<bool> onLanguageChanged;
  final void Function(Order order) onOpenEscrow;

  /// Tab to open first: 'game' | 'monetized'.
  final String initialCategory;

  /// Embedded in the Marketplace tab's Monetization / Game
  /// sub-tab (Gary 2026-12-17): no Scaffold/AppBar and no
  /// category switcher — the sub-tab IS the category.
  final bool embedded;

  const AccountMarketScreen({
    required this.l10n,
    required this.myanmar,
    required this.onLanguageChanged,
    required this.onOpenEscrow,
    this.initialCategory = 'game',
    this.embedded = false,
    super.key,
  });

  @override
  State<AccountMarketScreen> createState() => _AccountMarketScreenState();
}

class _AccountMarketScreenState extends State<AccountMarketScreen> {
  late String _category = widget.initialCategory;
  bool _mineOnly = false;

  L10n get l10n => LanguageScope.l10nOf(context, widget.l10n);

  @override
  void didUpdateWidget(AccountMarketScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialCategory != oldWidget.initialCategory) {
      _category = widget.initialCategory;
    }
  }

  AccountListingsService? get _service {
    try {
      return context.read<AccountListingsService?>();
    } catch (_) {
      return null;
    }
  }

  AuthService? get _auth {
    try {
      return context.read<AuthService?>();
    } catch (_) {
      return null;
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openSellForm() async {
    final auth = _auth;
    if (auth == null || !auth.isSignedIn) {
      _snack(l10n('signInToSell'));
      return;
    }
    final published = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => SellAccountScreen(
          l10n: l10n,
          myanmar: l10n.my,
          onLanguageChanged: widget.onLanguageChanged,
          initialCategory: _category,
        ),
      ),
    );
    if (published == true && mounted) _snack(l10n('listingPublished'));
  }

  void _buy(AccountListing listing) {
    final auth = _auth;
    if (auth == null || !auth.isSignedIn || auth.uid == null) {
      _snack(l10n('signInToBuy'));
      return;
    }
    if (auth.uid == listing.sellerId) {
      _snack(l10n('cannotBuyOwnAccount'));
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(listing.title,
                style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    height: kMyLineHeight)),
            const SizedBox(height: 2),
            Text('${listing.platform} · ${listing.sellerName}',
                style: const TextStyle(
                    fontSize: 12.5,
                    color: TpColors.muted,
                    height: kMyLineHeight)),
            const SizedBox(height: 12),
            _sheetRow(l10n('price'), '${formatMmk(listing.priceMmk)} MMK'),
            _sheetRow(l10n('fee'), '${formatMmk(listing.feeMmk)} MMK'),
            const Divider(height: 18),
            _sheetRow(l10n('total'), '${formatMmk(listing.totalMmk)} MMK',
                bold: true),
            const SizedBox(height: 8),
            Text(l10n('accountEscrowNote'),
                style: const TextStyle(
                    fontSize: 12.5,
                    color: TpColors.muted,
                    height: kMyLineHeight)),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                key: const ValueKey('accountBuyConfirm'),
                style: FilledButton.styleFrom(
                    backgroundColor: TpColors.green),
                onPressed: () {
                  Navigator.of(sheetContext).pop();
                  // Land in escrow above the Orders tab: pop the
                  // market route first so Back from chat goes to
                  // the order list, not back into the market.
                  Navigator.of(context).popUntil((r) => r.isFirst);
                  widget.onOpenEscrow(
                      listing.toOrder(buyerId: auth.uid!));
                },
                child: Text(l10n('buyNow'),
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

  Widget _sheetRow(String label, String value, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(label,
              style: TextStyle(
                  fontSize: 13,
                  color: bold ? TpColors.text : TpColors.muted,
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

  Future<void> _delete(AccountListing listing) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n('deleteListingConfirmTitle'),
            style: const TextStyle(height: kMyLineHeight)),
        content: Text(l10n('deleteListingConfirmBody'),
            style: const TextStyle(height: kMyLineHeight)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n('cancel')),
          ),
          FilledButton(
            key: const ValueKey('accountDeleteConfirm'),
            style:
                FilledButton.styleFrom(backgroundColor: TpColors.red),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n('deleteListing')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _service?.deleteListing(listing.id);
      if (mounted) _snack(l10n('listingDeleted'));
    } catch (e) {
      if (!mounted) return;
      final code = e is FirebaseException ? ' (${e.code})' : '';
      _snack('${l10n('somethingWentWrong')}$code');
    }
  }

  Future<void> _markSold(AccountListing listing) async {
    try {
      await _service?.setStatus(listing.id, 'sold');
    } catch (e) {
      if (!mounted) return;
      final code = e is FirebaseException ? ' (${e.code})' : '';
      _snack('${l10n('somethingWentWrong')}$code');
    }
  }

  /// Report a listing (audit M3): reason dialog, then a
  /// reports/{id} write for Admin Gary's queue. Failure is
  /// shown with its code — never a fake "sent".
  Future<void> _report(AccountListing listing) async {
    final auth = _auth;
    if (auth == null || !auth.isSignedIn || auth.uid == null) {
      _snack(l10n('signInToReport'));
      return;
    }
    // The dialog owns its TextEditingController (disposing one
    // here, while the exit animation still builds, corrupts
    // the build scope). Null = cancelled; '' = no reason given.
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _ReportReasonDialog(l10n: l10n),
    );
    if (reason == null || !mounted) return;
    try {
      final service = _service;
      if (service == null) {
        throw StateError('Reports are not available.');
      }
      await service.reportListing(
        listingId: listing.id,
        reporterId: auth.uid!,
        reason: reason,
      );
      if (mounted) _snack(l10n('reportSent'));
    } catch (e) {
      if (!mounted) return;
      final code = e is FirebaseException ? ' (${e.code})' : '';
      _snack('${l10n('somethingWentWrong')}$code');
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = _service;
    final auth = context.watch<AuthService?>();
    final uid = auth?.uid;
    final body = Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(widget.embedded ? l10n(_category == 'game' ? 'gameAccounts' : 'monetizedAccounts') : l10n('accountMarket'),
                          style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              height: kMyLineHeight)),
                    ),
                    FilledButton.icon(
                      key: const ValueKey('sellAccountButton'),
                      onPressed: _openSellForm,
                      style: FilledButton.styleFrom(
                        backgroundColor: TpColors.red,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        minimumSize: const Size(0, 36),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Icon(Icons.add, size: 16),
                      label: Text(l10n('sellAccount'),
                          style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              height: kMyLineHeight)),
                    ),
                  ],
                ),
              ),
              if (!widget.embedded)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<String>(
                    segments: [
                      ButtonSegment(
                        value: 'game',
                        icon: const Icon(Icons.sports_esports, size: 16),
                        label: Text(l10n('gameAccounts'),
                            style: const TextStyle(
                                fontSize: 12.5, height: kMyLineHeight)),
                      ),
                      ButtonSegment(
                        value: 'monetized',
                        icon: const Icon(Icons.monetization_on, size: 16),
                        label: Text(l10n('monetizedAccounts'),
                            style: const TextStyle(
                                fontSize: 12.5, height: kMyLineHeight)),
                      ),
                    ],
                    selected: {_category},
                    onSelectionChanged: (s) =>
                        setState(() => _category = s.first),
                    style: SegmentedButton.styleFrom(
                      selectedBackgroundColor:
                          TpColors.blue.withValues(alpha: 0.14),
                      selectedForegroundColor: TpColors.blue,
                    ),
                  ),
                ),
              ),
              if (uid != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Row(
                    children: [
                      ChoiceChip(
                        label: Text(l10n('allAccounts'),
                            style: const TextStyle(
                                fontSize: 12, height: kMyLineHeight)),
                        selected: !_mineOnly,
                        onSelected: (_) =>
                            setState(() => _mineOnly = false),
                        selectedColor: TpColors.blue,
                        labelStyle: TextStyle(
                            color:
                                !_mineOnly ? Colors.white : TpColors.text),
                        backgroundColor: Colors.white,
                        side: const BorderSide(color: TpColors.border),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        key: const ValueKey('myAccountListingsChip'),
                        label: Text(l10n('myAccountListings'),
                            style: const TextStyle(
                                fontSize: 12, height: kMyLineHeight)),
                        selected: _mineOnly,
                        onSelected: (_) =>
                            setState(() => _mineOnly = true),
                        selectedColor: TpColors.blue,
                        labelStyle: TextStyle(
                            color:
                                _mineOnly ? Colors.white : TpColors.text),
                        backgroundColor: Colors.white,
                        side: const BorderSide(color: TpColors.border),
                      ),
                    ],
                  ),
                ),
              Expanded(child: _list(service, uid, auth?.isAdmin ?? false)),
            ],
          ),
        ),
      );
    if (widget.embedded) return body;
    return Scaffold(
      appBar: TpAppBar(
        l10n: l10n,
        myanmar: l10n.my,
        onLanguageChanged: widget.onLanguageChanged,
      ),
      body: body,
    );
  }

  Widget _list(
      AccountListingsService? service, String? uid, bool isAdmin) {
    if (service == null) {
      return Center(
        child: Text(l10n('servicesUnavailable'),
            style: const TextStyle(
                fontSize: 13, color: TpColors.muted, height: kMyLineHeight)),
      );
    }
    final stream = _mineOnly && uid != null
        ? service.watchMine(uid)
        : service.watchActive(_category);
    return StreamBuilder<List<AccountListing>>(
      // New subscription per tab/filter (single-subscription
      // streams cannot be re-listened after a switch).
      key: ValueKey('accountList-$_category-$_mineOnly'),
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Text(l10n('somethingWentWrong'),
                key: const ValueKey('accountListError'),
                style: const TextStyle(
                    fontSize: 13,
                    color: TpColors.muted,
                    height: kMyLineHeight)),
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        var listings = snapshot.data ?? const <AccountListing>[];
        if (_mineOnly) {
          listings =
              listings.where((l) => l.category == _category).toList();
        }
        if (listings.isEmpty) {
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
                    child: Icon(
                        _category == 'game'
                            ? Icons.sports_esports
                            : Icons.monetization_on,
                        size: 32,
                        color: TpColors.blue),
                  ),
                  const SizedBox(height: 12),
                  Text(l10n('noAccountListings'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          height: kMyLineHeight)),
                  const SizedBox(height: 4),
                  Text(l10n('noAccountListingsSub'),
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
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
          children: [
            for (final listing in listings)
              AccountListingCard(
                key: ValueKey('accountListing_${listing.id}'),
                l10n: l10n,
                listing: listing,
                isMine: uid != null && uid == listing.sellerId,
                // Rules: nobody deletes while reserved (the
                // escrow order owns it); seller deletes only
                // while active, admin any non-reserved.
                canDelete: listing.status != 'reserved' &&
                    (isAdmin ||
                        (uid != null &&
                            uid == listing.sellerId &&
                            listing.isActive)),
                onBuy: () => _buy(listing),
                onDelete: () => _delete(listing),
                onMarkSold: () => _markSold(listing),
                onReport: () => _report(listing),
              ),
          ],
        );
      },
    );
  }
}

/// One account listing card: image (or placeholder icon),
/// platform + title, description, price, seller (+ verified
/// badge), Buy button — or manage actions on your own listing.
class AccountListingCard extends StatelessWidget {
  final L10n l10n;
  final AccountListing listing;
  final bool isMine;
  final bool canDelete;
  final VoidCallback onBuy;
  final VoidCallback onDelete;
  final VoidCallback onMarkSold;

  /// Report this listing (audit M3). Null hides the button
  /// (sell-form preview); never shown on your own listing.
  final VoidCallback? onReport;

  /// Load the seller image immediately (sell-form preview of
  /// your OWN url). In the market list this stays false: a
  /// seller-controlled URL must not auto-load on every
  /// viewer's device (tracking, re-audit M3) — tap to view.
  final bool autoLoadImage;

  const AccountListingCard({
    required this.l10n,
    required this.listing,
    required this.isMine,
    required this.canDelete,
    required this.onBuy,
    required this.onDelete,
    required this.onMarkSold,
    this.onReport,
    this.autoLoadImage = false,
    super.key,
  });

  String get _statusLabel => switch (listing.status) {
        'reserved' => l10n('listingStatusReserved'),
        'sold' => l10n('listingStatusSold'),
        _ => l10n('listingStatusActive'),
      };

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      color: TpColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: TpColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _ListingThumb(l10n: l10n, listing: listing,
                autoLoad: autoLoadImage),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(listing.platform,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: TpColors.blue,
                                height: kMyLineHeight)),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: (listing.isActive
                                  ? TpColors.green
                                  : TpColors.muted)
                              .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(_statusLabel,
                            style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: listing.isActive
                                    ? TpColors.green
                                    : TpColors.muted,
                                height: kMyLineHeight)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(listing.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          height: kMyLineHeight)),
                  if (listing.description.isNotEmpty)
                    Text(listing.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 12,
                            color: TpColors.muted,
                            height: kMyLineHeight)),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                          '${l10n('seller')}: ${listing.sellerName}',
                          style: const TextStyle(
                              fontSize: 12, height: kMyLineHeight)),
                      if (listing.sellerVerified)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: TpColors.green.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.verified,
                                  size: 11, color: TpColors.green),
                              const SizedBox(width: 3),
                              Text(l10n('verifiedSeller'),
                                  style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: TpColors.green,
                                      height: kMyLineHeight)),
                            ],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                            '${formatMmk(listing.priceMmk)} MMK',
                            style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: TpColors.blueDark,
                                height: kMyLineHeight)),
                      ),
                      if (isMine) ...[
                        Text(l10n('yourListing'),
                            style: const TextStyle(
                                fontSize: 11.5,
                                color: TpColors.muted,
                                height: kMyLineHeight)),
                        if (listing.isActive)
                          TextButton(
                            key: ValueKey(
                                'accountMarkSold_${listing.id}'),
                            onPressed: onMarkSold,
                            child: Text(l10n('markSold'),
                                style: const TextStyle(
                                    fontSize: 12,
                                    height: kMyLineHeight)),
                          ),
                      ] else if (listing.isActive)
                        SizedBox(
                          height: 34,
                          child: FilledButton(
                            key: ValueKey('accountBuy_${listing.id}'),
                            onPressed: onBuy,
                            style: FilledButton.styleFrom(
                              backgroundColor: TpColors.green,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            child: Text(l10n('buy'),
                                style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    height: kMyLineHeight)),
                          ),
                        ),
                      if (!isMine && onReport != null)
                        IconButton(
                          key: ValueKey('accountReport_${listing.id}'),
                          tooltip: l10n('reportListing'),
                          onPressed: onReport,
                          icon: const Icon(Icons.flag_outlined,
                              size: 19, color: TpColors.muted),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                              minWidth: 34, minHeight: 34),
                        ),
                      // Never while reserved, whatever the caller
                      // passed: the escrow order owns the listing
                      // until the function flips it.
                      if (canDelete && listing.status != 'reserved')
                        IconButton(
                          key: ValueKey('accountDelete_${listing.id}'),
                          tooltip: l10n('deleteListing'),
                          onPressed: onDelete,
                          icon: const Icon(Icons.delete_outline,
                              size: 19, color: TpColors.red),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                              minWidth: 34, minHeight: 34),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

}

/// Listing thumbnail. A seller-supplied https image is NEVER
/// auto-loaded in the market list (re-audit M3): the host
/// would learn every viewer's IP/UA/timing just for scrolling
/// past. The placeholder shows an eye badge; tapping loads
/// the image (that one request is then the viewer's choice).
/// Invalid/empty URLs keep the plain placeholder. The
/// sell-form preview of your own URL auto-loads.
class _ListingThumb extends StatefulWidget {
  final L10n l10n;
  final AccountListing listing;
  final bool autoLoad;
  const _ListingThumb({
    required this.l10n,
    required this.listing,
    this.autoLoad = false,
  });

  @override
  State<_ListingThumb> createState() => _ListingThumbState();
}

class _ListingThumbState extends State<_ListingThumb> {
  bool _revealed = false;

  @override
  Widget build(BuildContext context) {
    final listing = widget.listing;
    final placeholder = Container(
      width: 64,
      height: 64,
      decoration: BoxDecoration(
        color: TpColors.blueLight,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(
        listing.category == 'game'
            ? Icons.sports_esports
            : Icons.monetization_on,
        size: 30,
        color: TpColors.blue,
      ),
    );
    if (!FirestoreAccountListingsService.isValidImageUrl(
            listing.imageUrl) ||
        listing.imageUrl.trim().isEmpty) {
      return placeholder;
    }
    if (!widget.autoLoad && !_revealed) {
      return Semantics(
        button: true,
        label: widget.l10n('tapToViewImage'),
        child: InkWell(
          key: ValueKey('accountThumbTap_${listing.id}'),
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _revealed = true),
          child: Stack(
            children: [
              placeholder,
              Positioned(
                right: 4,
                bottom: 4,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: TpColors.blue,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.visibility_outlined,
                      size: 13, color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.network(
        listing.imageUrl,
        width: 64,
        height: 64,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => placeholder,
        loadingBuilder: (_, child, progress) =>
            progress == null ? child : placeholder,
      ),
    );
  }
}

/// Sell form: category, platform, title, description, price,
/// optional image URL, live preview, visible validation.
/// Publishes directly — no approval wait.
class SellAccountScreen extends StatefulWidget {
  final L10n l10n;
  final bool myanmar;
  final ValueChanged<bool> onLanguageChanged;
  final String initialCategory;

  const SellAccountScreen({
    required this.l10n,
    required this.myanmar,
    required this.onLanguageChanged,
    this.initialCategory = 'game',
    super.key,
  });

  @override
  State<SellAccountScreen> createState() => _SellAccountScreenState();
}

class _SellAccountScreenState extends State<SellAccountScreen> {
  late String _category = widget.initialCategory;
  final _platform = TextEditingController();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _price = TextEditingController();
  final _imageUrl = TextEditingController();
  String? _error;
  bool _publishing = false;

  L10n get l10n => LanguageScope.l10nOf(context, widget.l10n);

  @override
  void dispose() {
    _platform.dispose();
    _title.dispose();
    _description.dispose();
    _price.dispose();
    _imageUrl.dispose();
    super.dispose();
  }

  int? get _priceValue {
    final value =
        int.tryParse(_price.text.replaceAll(',', '').trim());
    return (value == null || value <= 0) ? null : value;
  }

  String? _validate() {
    if (_platform.text.trim().isEmpty) return l10n('enterPlatform');
    if (_title.text.trim().isEmpty) return l10n('enterTitle');
    if (_description.text.trim().isEmpty) {
      return l10n('enterDescription');
    }
    if (_priceValue == null) return l10n('enterValidPrice');
    if (isImpersonatingListingTitle(_title.text) ||
        isImpersonatingListingTitle(_platform.text) ||
        isImpersonatingListingDescription(_description.text)) {
      return l10n('listingTextNotAllowed');
    }
    final url = _imageUrl.text.trim();
    if (!FirestoreAccountListingsService.isValidImageUrl(url)) {
      return l10n('invalidImageUrl');
    }
    return null;
  }

  Future<void> _publish() async {
    final error = _validate();
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    AuthService? auth;
    AccountListingsService? service;
    try {
      auth = context.read<AuthService?>();
      service = context.read<AccountListingsService?>();
    } catch (_) {
      auth = null;
      service = null;
    }
    final uid = auth?.uid;
    if (auth == null || uid == null || service == null) {
      setState(() => _error = l10n('signInToSell'));
      return;
    }
    setState(() {
      _publishing = true;
      _error = null;
    });
    final listing = AccountListing(
      id: '',
      sellerId: uid,
      // Own name: displayName ?? 'Seller' (never email) — exactly
      // what the rules accept; never the localized label.
      sellerName: ownDisplayName(
          displayName: auth.currentUser?.displayName,
          fallback: 'Seller'),
      // Verified = approved agent or admin at post time; the
      // rules re-check this against the caller's real role.
      sellerVerified:
          auth.currentRole == 'agent' || auth.currentRole == 'admin',
      category: _category,
      platform: _platform.text.trim(),
      title: _title.text.trim(),
      description: _description.text.trim(),
      priceMmk: _priceValue!,
      imageUrl: _imageUrl.text.trim(),
      createdAt: DateTime.now(),
    );
    try {
      await service.createListing(listing);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      final code = e is FirebaseException ? ' (${e.code})' : '';
      setState(() {
        _publishing = false;
        _error = '${l10n('somethingWentWrong')}$code';
      });
    }
  }

  AccountListing get _preview => AccountListing(
        id: 'preview',
        sellerId: 'preview',
        sellerName: l10n('seller'),
        category: _category,
        platform: _platform.text.trim().isEmpty
            ? l10n('platformName')
            : _platform.text.trim(),
        title: _title.text.trim().isEmpty
            ? l10n('accountTitle')
            : _title.text.trim(),
        description: _description.text.trim(),
        priceMmk: _priceValue ?? 0,
        imageUrl: _imageUrl.text.trim(),
        createdAt: DateTime.now(),
      );

  Widget _field({
    required String keyName,
    required TextEditingController controller,
    required String label,
    String? hint,
    int maxLines = 1,
    TextInputType? keyboardType,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        key: ValueKey(keyName),
        controller: controller,
        maxLines: maxLines,
        keyboardType: keyboardType,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          labelStyle: const TextStyle(height: kMyLineHeight),
          hintStyle: const TextStyle(fontSize: 12.5),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
        style: const TextStyle(fontSize: 13.5, height: kMyLineHeight),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TpAppBar(
        l10n: l10n,
        myanmar: l10n.my,
        onLanguageChanged: widget.onLanguageChanged,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              Text(l10n('sellAccount'),
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      height: kMyLineHeight)),
              const SizedBox(height: 12),
              Text(l10n('accountCategory'),
                  style: const TextStyle(
                      fontSize: 12.5,
                      color: TpColors.muted,
                      height: kMyLineHeight)),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<String>(
                  segments: [
                    ButtonSegment(
                      value: 'game',
                      icon: const Icon(Icons.sports_esports, size: 16),
                      label: Text(l10n('gameAccounts'),
                          style: const TextStyle(
                              fontSize: 12.5, height: kMyLineHeight)),
                    ),
                    ButtonSegment(
                      value: 'monetized',
                      icon:
                          const Icon(Icons.monetization_on, size: 16),
                      label: Text(l10n('monetizedAccounts'),
                          style: const TextStyle(
                              fontSize: 12.5, height: kMyLineHeight)),
                    ),
                  ],
                  selected: {_category},
                  onSelectionChanged: (s) =>
                      setState(() => _category = s.first),
                  style: SegmentedButton.styleFrom(
                    selectedBackgroundColor:
                        TpColors.blue.withValues(alpha: 0.14),
                    selectedForegroundColor: TpColors.blue,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              _field(
                keyName: 'sellPlatformField',
                controller: _platform,
                label: l10n('platformName'),
                hint: l10n('platformHint'),
              ),
              _field(
                keyName: 'sellTitleField',
                controller: _title,
                label: l10n('accountTitle'),
                hint: l10n('accountTitleHint'),
              ),
              _field(
                keyName: 'sellDescriptionField',
                controller: _description,
                label: l10n('accountDescription'),
                hint: l10n('accountDescriptionHint'),
                maxLines: 3,
              ),
              _field(
                keyName: 'sellPriceField',
                controller: _price,
                label: l10n('priceMmk'),
                keyboardType: TextInputType.number,
              ),
              _field(
                keyName: 'sellImageUrlField',
                controller: _imageUrl,
                label: l10n('imageUrlOptional'),
                hint: l10n('imageUrlHint'),
                keyboardType: TextInputType.url,
              ),
              if (_error != null) ...[
                Text(_error!,
                    key: const ValueKey('sellAccountError'),
                    style: const TextStyle(
                        fontSize: 12.5,
                        color: TpColors.red,
                        height: kMyLineHeight)),
                const SizedBox(height: 10),
              ],
              Text(l10n('preview'),
                  style: const TextStyle(
                      fontSize: 12.5,
                      color: TpColors.muted,
                      height: kMyLineHeight)),
              const SizedBox(height: 6),
              AccountListingCard(
                l10n: l10n,
                listing: _preview,
                isMine: true,
                autoLoadImage: true,
                canDelete: false,
                onBuy: () {},
                onDelete: () {},
                onMarkSold: () {},
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  key: const ValueKey('publishAccountButton'),
                  onPressed: _publishing ? null : _publish,
                  style: FilledButton.styleFrom(
                      backgroundColor: TpColors.blue),
                  child: Text(l10n('publishListing'),
                      style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          height: kMyLineHeight)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Report-reason dialog (audit M3). Pops with the reason text
/// (possibly empty) on confirm, null on cancel.
class _ReportReasonDialog extends StatefulWidget {
  final L10n l10n;
  const _ReportReasonDialog({required this.l10n});

  @override
  State<_ReportReasonDialog> createState() => _ReportReasonDialogState();
}

class _ReportReasonDialogState extends State<_ReportReasonDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = widget.l10n;
    return AlertDialog(
      title: Text(l10n('reportListing'),
          style: const TextStyle(height: kMyLineHeight)),
      content: TextField(
        key: const ValueKey('reportReasonField'),
        controller: _controller,
        maxLines: 3,
        maxLength: 500,
        decoration: InputDecoration(
          hintText: l10n('reportReasonHint'),
          hintStyle: const TextStyle(fontSize: 12.5),
          border: const OutlineInputBorder(),
        ),
        style: const TextStyle(fontSize: 13, height: kMyLineHeight),
      ),
      actions: [
        TextButton(
          key: const ValueKey('reportCancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n('cancel')),
        ),
        FilledButton(
          key: const ValueKey('reportConfirm'),
          style: FilledButton.styleFrom(backgroundColor: TpColors.red),
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(l10n('reportListing'),
              style: const TextStyle(height: kMyLineHeight)),
        ),
      ],
    );
  }
}
