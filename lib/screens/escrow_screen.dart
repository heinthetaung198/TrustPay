import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data.dart';
import '../l10n.dart';
import '../rates.dart';
import '../rates_store.dart';
import '../services/auth_service.dart';
import '../services/chat_service.dart';
import '../services/fcm_service.dart';
import '../services/orders_service.dart';
import '../widgets.dart';

/// Orders tab: Chat + Escrow for the order confirmed on the
/// Marketplace order card. No demo data: without an order it shows an
/// empty state; with one, the amount defaults to the order's amount,
/// the totals are amount x live effective rate +/- 1% fee, and the
/// chat starts with an order-summary line plus an admin line.
/// Three people are in the chat: You, the Agent, and Admin (Gary).
///
/// Chat is shared over Firestore when [orderId] is set (the id
/// returned by OrdersService.createOrder when the order card was
/// confirmed): messages stream in real time via
/// ChatService.watchMessages and sends go through
/// ChatService.sendMessage. Without an order id (degraded mode —
/// Firebase unavailable / offline / signed out) the chat stays
/// local-only exactly as before, and a failed remote send falls
/// back to the local list so the message is never lost on screen.
///
/// The bell button notifies Admin & Agent: it tries the FCM
/// permission/token flow first, and always keeps the local-only
/// confirmation (system line + snackbar). A denied permission or a
/// missing backend changes nothing about that confirmation.
class EscrowScreen extends StatefulWidget {
  final L10n l10n;
  final Order? order;
  final String? orderId;
  const EscrowScreen({
    required this.l10n,
    required this.order,
    this.orderId,
    super.key,
  });

  @override
  State<EscrowScreen> createState() => _EscrowScreenState();
}

class _EscrowScreenState extends State<EscrowScreen> {
  bool _paid = false;
  bool _notified = false;
  Timer? _notifyTimer;
  final _chatController = TextEditingController();
  final _scrollController = ScrollController();
  final List<ChatMessage> _userMessages = [];

  /// Timeline step reached: 0 = order created, 1 = paid/sent,
  /// 2 = escrow confirmed, 3 = agent sent, 4 = completed.
  int get _step => _paid ? 2 : 0;

  Order? get _order => widget.order;

  @override
  void initState() {
    super.initState();
    _resetForOrder();
  }

  @override
  void didUpdateWidget(covariant EscrowScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new order (different listing / direction / amount) resets
    // the chat and the paid state. The order id arriving later —
    // the background persist finishing after the optimistic
    // landing — does NOT reset anything: the trade is the same,
    // only its Firestore id arrived. Typed messages and the paid
    // state from the local-only window survive it.
    if (oldWidget.order?.listing.id != widget.order?.listing.id ||
        oldWidget.order?.direction != widget.order?.direction ||
        oldWidget.order?.amount != widget.order?.amount ||
        oldWidget.order?.payMmk != widget.order?.payMmk) {
      _resetForOrder();
    } else if (oldWidget.orderId == null &&
        widget.orderId != null &&
        _paid) {
      // Paid while the order was still local-only: record it on
      // the shared order now that the id exists. Best-effort —
      // a failed write changes nothing on screen.
      final orderId = widget.orderId!;
      try {
        final orders = context.read<OrdersService>();
        unawaited(Future(() async {
          try {
            await orders.updateOrderStatus(orderId, 'paid');
          } catch (_) {}
        }));
      } catch (_) {}
    }
  }

  void _resetForOrder() {
    _paid = false;
    _notified = false;
    _notifyTimer?.cancel();
    _userMessages.clear();
    // A new order always lands at the top of the chat: the
    // ListView keeps its scroll position across tab switches and
    // orders (IndexedStack), so without this the user lands
    // mid-screen — e.g. at the payment panel they scrolled to
    // on the previous order — instead of in the chat.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) _scrollController.jumpTo(0);
    });
  }

  @override
  void dispose() {
    _notifyTimer?.cancel();
    _chatController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  /// The order's numbers are fixed at order creation — the
  /// escrow card shows them read-only and never recomputes them
  /// from typed input. All money below comes from the order's
  /// own getters (exchange / fee / total), so the card, the chat
  /// summary line and the order card agree exactly.

  /// MMK per 1 unit of foreign currency at the agent's SELL price
  /// (what a buyer pays per unit). Display-only: the range hint
  /// under the locked amount.
  double get _buyUnitMmk {
    final order = _order!;
    return mmkPerUnit(order.listing.currency, order.listing.sellPrice);
  }

  /// Buy pay range in MMK, converted from the listing's foreign
  /// min/max (same conversion as the order card).
  int get _minPayMmk =>
      (_order!.listing.minAmount * _buyUnitMmk * 1.01).ceil();
  int get _maxPayMmk =>
      (_order!.listing.maxAmount * _buyUnitMmk * 1.01).floor();

  String _summaryLine(CurrencyRate rate) {
    final order = _order!;
    final l10n = widget.l10n;
    final dir = order.direction == 'buy' ? l10n('buy') : l10n('sell');
    // Buy shows the foreign the user receives; Sell the foreign
    // the user sells.
    final amountText = order.direction == 'buy'
        ? formatForeign(order.receiveForeign)
        : formatForeign(order.amount);
    return '${l10n('orderSummary')}: $dir $amountText '
        '${order.listing.currency} • '
        '${order.rateText(rate)} • '
        // Sell: the total is the NET amount the user receives
        // (fee already deducted), so it is labelled as such.
        '${order.direction == 'sell' ? l10n('totalYouWillReceive') : l10n('total')} '
        '${formatMmk(order.totalMmkValue)} MMK';
  }

  /// The two system lines every chat starts with: the order
  /// summary and the admin line. (No KPay number is invented —
  /// the admin line is a UI string; the number arrives in the
  /// chat from Admin Gary himself.)
  List<ChatMessage> _systemMessages(CurrencyRate rate) => [
        ChatMessage(_summaryLine(rate), false, ''),
        ChatMessage(widget.l10n('adminWillSendKpay'), false, '',
            isAdmin: true),
      ];

  AuthService? get _auth {
    try {
      return context.read<AuthService?>();
    } catch (_) {
      return null;
    }
  }

  ChatService? get _chatService {
    try {
      return context.read<ChatService>();
    } catch (_) {
      return null;
    }
  }

  String? get _myUid => _auth?.currentUser?.uid;

  /// My role in THIS trade: 'admin' for Gary, 'agent' when I am
  /// the agent on the order, 'buyer' otherwise. The rules check
  /// this against the parent order, so it must be derived, never
  /// typed by the user.
  String _myTradeRole(Order order, String uid) {
    if (_auth?.isAdmin == true) return 'admin';
    if (uid == order.resolvedAgentId) return 'agent';
    return 'buyer';
  }

  /// A remote message as a display message: fromMe by sender id,
  /// sender name labelled for the other side (Admin Gary / the
  /// agent's name / the sender's display name).
  ChatMessage _displayMessage(ChatMessage msg, Order order) {
    final uid = _myUid;
    final fromMe = msg.senderId != null && msg.senderId == uid;
    final label = msg.senderRole == 'admin'
        ? widget.l10n('adminGary')
        : msg.senderRole == 'agent'
            ? order.listing.agentName
            : (msg.senderName ?? widget.l10n('you'));
    return ChatMessage(
      msg.text,
      fromMe,
      msg.time,
      isAdmin: msg.senderRole == 'admin',
      id: msg.id,
      senderId: msg.senderId,
      senderRole: msg.senderRole,
      senderName: fromMe ? null : label,
      createdAt: msg.createdAt,
    );
  }

  Future<void> _sendMessage() async {
    final text = _chatController.text.trim();
    if (text.isEmpty) return;
    _chatController.clear();
    final orderId = widget.orderId;
    final order = _order;
    if (orderId != null && order != null) {
      try {
        final uid = _myUid;
        final chat = _chatService;
        if (uid != null && chat != null) {
          final auth = _auth;
          final name = auth?.currentUser?.displayName ??
              auth?.currentUser?.email ??
              widget.l10n('you');
          await chat.sendMessage(
            orderId,
            senderId: uid,
            senderRole: _myTradeRole(order, uid),
            senderName: name,
            text: text,
          );
          // Sent: the remote stream shows it. Nothing local to add.
          return;
        }
      } catch (_) {
        // Degraded mode (Firebase unavailable / offline): fall
        // through to the local list below.
      }
    }
    final now = DateTime.now();
    final time =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    setState(() {
      _userMessages.add(ChatMessage(text, true, time));
    });
  }

  /// Noti button: tells Admin & Agent about this order. First
  /// tries the real push flow (permission + token via FCM); any
  /// outcome — denied, no Firebase, offline — leaves the
  /// local-only confirmation below untouched, exactly as before
  /// (system line + snackbar confirming it was recorded).
  Future<void> _notify() async {
    try {
      final fcm = context.read<FcmService?>();
      await fcm?.requestPermissionAndStoreToken();
    } catch (_) {
      // Push is best-effort; the local confirmation still stands.
    }
    if (!mounted) return;
    setState(() {
      _notified = true;
      _userMessages.add(ChatMessage(widget.l10n('youNotified'), false, ''));
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(widget.l10n('notiSent'))),
    );
    _notifyTimer?.cancel();
    _notifyTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _notified = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final order = _order;
    if (order == null) return _emptyState();
    final rate =
        context.watch<RatesStore>().rateFor(order.listing.currency);
    if (rate == null) return _emptyState();
    final l10n = widget.l10n;
    return ListView(
      controller: _scrollController,
      children: [
        _orderHeader(order, rate, l10n),
        _chatSection(order, rate, l10n),
        _escrowCard(order, rate, l10n),
        _timeline(order, l10n),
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
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  height: kMyLineHeight),
            ),
            const SizedBox(height: 4),
            Text(
              l10n('selectListingSub'),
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

  Widget _orderHeader(Order order, CurrencyRate rate, L10n l10n) {
    final listing = order.listing;
    final isBuy = order.direction == 'buy';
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
                          listing.agentName,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              height: kMyLineHeight),
                        ),
                      ),
                      const SizedBox(width: 6),
                      NewBadge(l10n),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${isBuy ? l10n('buy') : l10n('sell')} '
                    '${listing.currency} • ${order.rateText(rate)}',
                    style: const TextStyle(
                        fontSize: 11,
                        color: TpColors.muted,
                        height: kMyLineHeight),
                  ),
                ],
              ),
            ),
            Text(
              l10n.tradesCount(0),
              style: const TextStyle(
                  fontSize: 11,
                  color: TpColors.muted,
                  height: kMyLineHeight),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chatSection(Order order, CurrencyRate rate, L10n l10n) {
    final orderId = widget.orderId;
    final chat = _chatService;
    if (orderId == null || chat == null) {
      // Local-only chat (no order in Firestore yet): the two
      // system lines plus whatever the user typed.
      return _chatCard(
          order, l10n, [..._systemMessages(rate), ..._userMessages]);
    }
    return StreamBuilder<List<ChatMessage>>(
      stream: chat.watchMessages(orderId),
      builder: (context, snapshot) {
        final remote = snapshot.data ?? const <ChatMessage>[];
        return _chatCard(order, l10n, [
          ..._systemMessages(rate),
          ...remote.map((m) => _displayMessage(m, order)),
          // Messages typed while the remote send failed stay
          // visible locally below the shared history.
          ..._userMessages,
        ]);
      },
    );
  }

  Widget _chatCard(Order order, L10n l10n, List<ChatMessage> messages) {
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
                Text(l10n('chatEscrow'),
                    style: Theme.of(context).textTheme.titleSmall),
                const Spacer(),
                IconButton(
                  key: const ValueKey('notiButton'),
                  tooltip: l10n('notifyAdminAgent'),
                  onPressed: _notify,
                  icon: Icon(
                    _notified
                        ? Icons.notifications_active
                        : Icons.notifications_outlined,
                    size: 20,
                    color:
                        _notified ? TpColors.green : TpColors.muted,
                  ),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Three participants: You, the Agent, and Admin (Gary).
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _participantChip(Icons.person, l10n('you'), TpColors.blue),
                _participantChip(Icons.storefront, order.listing.agentName,
                    TpColors.green),
                _participantChip(
                    Icons.shield, l10n('adminGary'), TpColors.gold),
              ],
            ),
            const SizedBox(height: 10),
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

  Widget _participantChip(IconData icon, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: color,
                  height: kMyLineHeight),
            ),
          ),
        ],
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
        child: msg.isAdmin
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.shield,
                      size: 14, color: TpColors.gold),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      msg.text,
                      style: const TextStyle(
                          fontSize: 12.5,
                          color: TpColors.blueDark,
                          height: kMyLineHeight),
                    ),
                  ),
                ],
              )
            : Text(
                msg.text,
                style: const TextStyle(
                    fontSize: 12.5,
                    color: TpColors.blueDark,
                    height: kMyLineHeight),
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
            // Remote messages from the other side carry the
            // sender's name (Admin Gary / the agent / the buyer).
            if (!isMe && msg.senderName != null) ...[
              Text(
                msg.senderName!,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: msg.senderRole == 'admin'
                      ? TpColors.gold
                      : TpColors.muted,
                  height: kMyLineHeight,
                ),
              ),
              const SizedBox(height: 2),
            ],
            Text(
              msg.text,
              style: TextStyle(
                fontSize: 13,
                color: isMe ? Colors.white : TpColors.text,
                height: kMyLineHeight,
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

  /// The escrow card: the order's numbers are LOCKED — the amount
  /// is read-only text, fixed at order creation (no editable
  /// field). Below the rate it shows the money flow role by role:
  /// what You give and get, what the Agent sends and gets, and
  /// Admin Gary's 1% fee. The fee always goes to Admin Gary; the
  /// agent always transacts at the gross exchange amount.
  ///   Buy:  You pay total MMK → get foreign. Agent sends foreign
  ///         → gets exchange MMK. Admin: fee MMK (1%).
  ///   Sell: You send foreign → get net MMK. Agent sends exchange
  ///         MMK → gets foreign. Admin: fee MMK (1%).
  /// The escrow card: the order's numbers are LOCKED — the amount
  /// is read-only text, fixed at order creation (no editable
  /// field). Fee and total come from the order's fixed values,
  /// never recomputed from typed input. Layout, rows and content
  /// are otherwise exactly as before.
  Widget _escrowCard(Order order, CurrencyRate rate, L10n l10n) {
    final listing = order.listing;
    final isBuy = order.direction == 'buy';
    // All money is the order's fixed values — locked at order
    // creation, never recomputed from typed input.
    final exchange = order.exchangeMmk;
    final fee = order.feeMmkValue;
    final total = order.totalMmkValue;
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
            _moneyRow(
              l10n('rate'),
              '${isBuy ? l10n('buy') : l10n('sell')} ${listing.currency}',
              order.rateText(rate),
            ),
            Row(
              children: [
                Text(
                    isBuy ? l10n('payAmountMmk') : l10n('amount'),
                    style: const TextStyle(
                        fontSize: 13,
                        color: TpColors.muted,
                        height: kMyLineHeight)),
                const Spacer(),
                // Locked: the amount is read-only text — the
                // order's fixed amount, not an editable field.
                Text(
                  isBuy
                      ? '${formatMmk(total)} MMK'
                      : '${formatForeign(order.amount)} ${listing.currency}',
                  style: const TextStyle(
                      fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              isBuy
                  ? l10n.mmkRange(
                      formatMmk(_minPayMmk), formatMmk(_maxPayMmk))
                  : '${formatForeign(listing.minAmount)} – '
                      '${formatForeign(listing.maxAmount)} ${listing.currency}',
              style: const TextStyle(
                  fontSize: 11,
                  color: TpColors.muted,
                  height: kMyLineHeight),
            ),
            const SizedBox(height: 6),
            _moneyRow(l10n('fee'), '1%', '${formatMmk(fee)} MMK'),
            if (isBuy)
              _moneyRow(
                l10n('youReceive'),
                '≈ ${formatMmk(exchange)} MMK',
                '${formatForeign(order.receiveForeign)} '
                '${listing.currency}',
              ),
            const Divider(height: 16),
            _moneyRow(
              // Sell: the net total is what the user RECEIVES, so
              // it is labelled as such (the old "သင် ရရှိမည်" label showed
              // this pre-fee amount and looked like the payout). Buy
              // keeps "စုစုပေါင်း" — that total is what they pay.
              isBuy ? l10n('total') : l10n('totalYouWillReceive'),
              isBuy ? l10n('payTo') : l10n('receiveViaKpay'),
              '${formatMmk(total)} MMK',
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
                        // Record the payment on the shared order when
                        // this trade lives in Firestore (orderId set):
                        // buyer pending_payment -> paid. Best-effort —
                        // the local paid state already shows, and a
                        // failed write (degraded mode) changes
                        // nothing on screen. The service is read
                        // synchronously here (before the async gap).
                        final orderId = widget.orderId;
                        if (orderId != null) {
                          final orders =
                              context.read<OrdersService>();
                          unawaited(Future(() async {
                            try {
                              await orders.updateOrderStatus(
                                  orderId, 'paid');
                            } catch (_) {}
                          }));
                        }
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
                  _paid
                      ? l10n('escrowConfirmed')
                      : isBuy
                          ? l10n('payToEscrow')
                          : l10n('sendToEscrow'),
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      height: kMyLineHeight),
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
                  color: bold ? TpColors.text : TpColors.muted,
                  height: kMyLineHeight)),
          const Spacer(),
          Flexible(
            child: Text(
              left,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: TextStyle(
                  fontSize: 12,
                  color: TpColors.muted,
                  fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
                  height: kMyLineHeight),
            ),
          ),
          const SizedBox(width: 8),
          Text(right,
              style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                  height: kMyLineHeight)),
        ],
      ),
    );
  }

  Widget _timeline(Order order, L10n l10n) {
    // Steps adapt to the direction: a buyer pays MMK to escrow and
    // the agent sends the foreign currency; a seller sends the
    // foreign currency to escrow and the agent sends MMK.
    final steps = order.direction == 'buy'
        ? [
            l10n('orderCreated'),
            l10n('buyerPaid'),
            l10n('escrowConfirmed'),
            l10n('agentSent'),
            l10n('done'),
          ]
        : [
            l10n('orderCreated'),
            l10n('youSentToEscrow'),
            l10n('escrowConfirmed'),
            l10n('agentSentMmk'),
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
                height: kMyLineHeight,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
