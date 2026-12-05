import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data.dart';
import '../l10n.dart';
import '../rates.dart';
import '../rates_store.dart';
import '../widgets.dart';

/// Orders tab: Chat + Escrow for the listing the user tapped.
/// No demo data: without a listing it shows an empty state; with one,
/// the amount defaults to the listing's min, the total is
/// amount x effective rate + 1% fee, and the chat starts empty with
/// only an order-summary system line.
class EscrowScreen extends StatefulWidget {
  final L10n l10n;
  final Listing? listing;
  const EscrowScreen({
    required this.l10n,
    required this.listing,
    super.key,
  });

  @override
  State<EscrowScreen> createState() => _EscrowScreenState();
}

class _EscrowScreenState extends State<EscrowScreen> {
  bool _paid = false;
  final _amountController = TextEditingController();
  final _chatController = TextEditingController();
  final List<ChatMessage> _userMessages = [];

  /// Timeline step reached: 0 = order created, 1 = buyer paid,
  /// 2 = escrow confirmed, 3 = merchant sent, 4 = completed.
  int get _step => _paid ? 2 : 0;

  Listing? get _listing => widget.listing;

  @override
  void initState() {
    super.initState();
    _resetForListing();
  }

  @override
  void didUpdateWidget(covariant EscrowScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.listing?.id != widget.listing?.id) {
      _resetForListing();
    }
  }

  void _resetForListing() {
    _paid = false;
    _userMessages.clear();
    final listing = _listing;
    _amountController.text =
        listing == null ? '' : formatForeign(listing.minAmount);
  }

  @override
  void dispose() {
    _amountController.dispose();
    _chatController.dispose();
    super.dispose();
  }

  /// Amount clamped to the listing's [min, max] range.
  double get _amount {
    final listing = _listing;
    if (listing == null) return 0;
    final parsed = double.tryParse(_amountController.text.trim());
    if (parsed == null) return listing.minAmount;
    return parsed.clamp(listing.minAmount, listing.maxAmount);
  }

  /// MMK per 1 unit of foreign currency at the listing's live rate.
  double _mmkPerUnit(CurrencyRate rate) {
    final listing = _listing!;
    final effective =
        effectiveDisplayValue(rate, listing.side, listing.margin);
    return mmkPerUnit(listing.currency, effective);
  }

  int _baseMmk(CurrencyRate rate) =>
      (_amount * _mmkPerUnit(rate)).round();
  int _feeMmk(CurrencyRate rate) => (_baseMmk(rate) * 0.01).round();
  int _totalMmk(CurrencyRate rate) => _baseMmk(rate) + _feeMmk(rate);

  String _summaryLine(CurrencyRate rate) {
    final listing = _listing!;
    final l10n = widget.l10n;
    return '${l10n('orderSummary')}: ${formatForeign(_amount)} '
        '${listing.currency} • '
        '${effectiveRateText(rate, listing.side, listing.margin)} • '
        '${l10n('total')} ${formatMmk(_totalMmk(rate))} MMK';
  }

  void _sendMessage() {
    final text = _chatController.text.trim();
    if (text.isEmpty) return;
    final now = DateTime.now();
    final time =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    setState(() {
      _userMessages.add(ChatMessage(text, true, time));
      _chatController.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final listing = _listing;
    if (listing == null) return _emptyState();
    final rate = context.watch<RatesStore>().rateFor(listing.currency);
    if (rate == null) return _emptyState();
    final l10n = widget.l10n;
    return ListView(
      children: [
        _listingHeader(listing, rate, l10n),
        _chatSection(rate, l10n),
        _escrowCard(rate, l10n),
        _timeline(l10n),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _emptyState() {
    final l10n = widget.l10n;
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
              child: const Icon(Icons.receipt_long_outlined,
                  size: 32, color: TpColors.blue),
            ),
            const SizedBox(height: 12),
            Text(
              l10n('selectListing'),
              style: const TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              l10n('selectListingSub'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: TpColors.muted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _listingHeader(
      Listing listing, CurrencyRate rate, L10n l10n) {
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      elevation: 0,
      color: TpColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: TpColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            CurrencyChip(listing.currency),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          listing.merchantName,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w700),
                        ),
                      ),
                      const SizedBox(width: 6),
                      NewBadge(l10n),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    listing.side == 'sell'
                        ? l10n('merchantSells')
                        : l10n('merchantBuys'),
                    style: const TextStyle(
                        fontSize: 11, color: TpColors.muted),
                  ),
                ],
              ),
            ),
            Text(
              '0 ${l10n('trades')}',
              style: const TextStyle(fontSize: 11, color: TpColors.muted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chatSection(CurrencyRate rate, L10n l10n) {
    // Chat starts empty: only the order-summary system line,
    // then whatever the user actually types.
    final messages = [
      ChatMessage(_summaryLine(rate), false, ''),
      ..._userMessages,
    ];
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
            ...messages.map((msg) => _bubble(msg)),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _chatController,
                    decoration: InputDecoration(
                      hintText: l10n('typeMessage'),
                      hintStyle: const TextStyle(fontSize: 13),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(20),
                        borderSide: const BorderSide(color: TpColors.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(20),
                        borderSide: const BorderSide(color: TpColors.border),
                      ),
                    ),
                    onSubmitted: (_) => _sendMessage(),
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: _sendMessage,
                  borderRadius: BorderRadius.circular(18),
                  child: const CircleAvatar(
                    radius: 18,
                    backgroundColor: TpColors.blue,
                    child: Icon(Icons.send, size: 16, color: Colors.white),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _bubble(ChatMessage msg) {
    final isMe = msg.fromMe;
    final isSystem = !isMe && msg.time.isEmpty;
    if (isSystem) {
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: TpColors.blueLight,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          msg.text,
          style: const TextStyle(fontSize: 12.5, color: TpColors.blueDark),
        ),
      );
    }
    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: const BoxConstraints(maxWidth: 280),
        decoration: BoxDecoration(
          color: isMe ? TpColors.blue : TpColors.bg,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(12),
            topRight: const Radius.circular(12),
            bottomLeft: Radius.circular(isMe ? 12 : 2),
            bottomRight: Radius.circular(isMe ? 2 : 12),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              msg.text,
              style: TextStyle(
                fontSize: 13,
                color: isMe ? Colors.white : TpColors.text,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              msg.time,
              style: TextStyle(
                fontSize: 10,
                color: isMe ? Colors.white70 : TpColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _escrowCard(CurrencyRate rate, L10n l10n) {
    final listing = _listing!;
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
                const Icon(Icons.shield_outlined,
                    size: 18, color: TpColors.blue),
                const SizedBox(width: 6),
                Text(l10n('escrowOrder'),
                    style: Theme.of(context).textTheme.titleSmall),
              ],
            ),
            const SizedBox(height: 10),
            _moneyRow(l10n('rate'), listing.side == 'sell'
                    ? l10n('merchantSells')
                    : l10n('merchantBuys'),
                effectiveRateText(rate, listing.side, listing.margin)),
            Row(
              children: [
                Text(l10n('amount'),
                    style: const TextStyle(
                        fontSize: 13, color: TpColors.muted)),
                const Spacer(),
                SizedBox(
                  width: 140,
                  child: TextField(
                    key: const ValueKey('escrowAmountField'),
                    controller: _amountController,
                    keyboardType: const TextInputType.numberWithOptions(
                        decimal: true),
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                        fontSize: 13.5, fontWeight: FontWeight.w700),
                    decoration: InputDecoration(
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 6),
                      suffixText: listing.currency,
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() {}),
                    onEditingComplete: () {
                      // Rewrite the field to the clamped amount.
                      setState(() {
                        _amountController.text = formatForeign(_amount);
                      });
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${formatForeign(listing.minAmount)} – '
              '${formatForeign(listing.maxAmount)} ${listing.currency}',
              style: const TextStyle(fontSize: 11, color: TpColors.muted),
            ),
            const SizedBox(height: 6),
            _moneyRow(l10n('fee'), '1%', '${formatMmk(_feeMmk(rate))} MMK'),
            const Divider(height: 16),
            _moneyRow(
              l10n('total'),
              l10n('payTo'),
              '${formatMmk(_totalMmk(rate))} MMK',
              bold: true,
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 40,
              child: ElevatedButton(
                onPressed: _paid
                    ? null
                    : () {
                        setState(() => _paid = true);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(l10n('demoPaid'))),
                        );
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: TpColors.green,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor:
                      TpColors.green.withValues(alpha: 0.6),
                  disabledForegroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Text(
                  _paid ? l10n('escrowConfirmed') : l10n('payToEscrow'),
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _moneyRow(String label, String left, String right,
      {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(label,
              style: TextStyle(
                  fontSize: 13,
                  color: bold ? TpColors.text : TpColors.muted)),
          const Spacer(),
          Flexible(
            child: Text(
              left,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: TextStyle(
                  fontSize: 12,
                  color: TpColors.muted,
                  fontWeight: bold ? FontWeight.w700 : FontWeight.w400),
            ),
          ),
          const SizedBox(width: 8),
          Text(right,
              style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _timeline(L10n l10n) {
    final steps = [
      l10n('orderCreated'),
      l10n('buyerPaid'),
      l10n('escrowConfirmed'),
      l10n('merchantSent'),
      l10n('done'),
    ];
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
          children: [
            for (var i = 0; i < steps.length; i++) _stepRow(i, steps[i]),
          ],
        ),
      ),
    );
  }

  Widget _stepRow(int index, String label) {
    final done = index < _step;
    final current = index == _step;
    final color =
        done ? TpColors.green : (current ? TpColors.blue : TpColors.muted);
    final isLast = index == 4;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: done || current ? color : TpColors.bg,
                shape: BoxShape.circle,
                border: Border.all(
                    color: done || current ? color : TpColors.border),
              ),
              child: Icon(
                done ? Icons.check : Icons.circle,
                size: 12,
                color: done || current ? Colors.white : TpColors.muted,
              ),
            ),
            if (!isLast)
              Container(
                width: 2,
                height: 18,
                color: done ? TpColors.green : TpColors.border,
              ),
          ],
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight:
                    current ? FontWeight.w700 : FontWeight.w400,
                color: done || current ? TpColors.text : TpColors.muted,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
