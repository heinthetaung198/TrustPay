import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart'
    show FirebaseException;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data.dart';
import '../language_scope.dart';
import '../l10n.dart';
import '../name_screening.dart';
import '../rates.dart';
import '../rates_store.dart';
import '../services/auth_service.dart';
import '../services/chat_service.dart';
import '../services/fcm_service.dart';
import '../services/orders_service.dart';
import '../services/unread_badges.dart';
import '../tp_app_bar.dart';
import '../widgets.dart';

/// Chat + Escrow for one order, pushed from the Orders tab list
/// (or landed in directly when a Marketplace order is confirmed).
/// No demo data: without an order it shows an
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
/// local-only. With an order id a failed remote send is shown as
/// an error and the typed text is restored — it must NEVER
/// silently fall back to the local list, or the sender thinks
/// the message was delivered when nobody else can see it.
///
/// The bell button is a REAL ping: it writes pings/{id} and the
/// notifyPing Cloud Function sends FCM + Telegram to the other
/// participants (5-minute cooldown per order + sender).
/// [EscrowScreen] as a pushed route — how the Orders tab list,
/// the agent (Incoming Orders), the admin (All Orders) and the
/// Marketplace order-confirm landing open an order's chat. Same
/// pattern as every other pushed screen: Scaffold + shared
/// TpAppBar (TrustPay + language + bell, blue back arrow that
/// pops), body capped at the app's 640px column so it is
/// phone-width safe.
class PushedEscrowScreen extends StatelessWidget {
  final L10n l10n;
  final Order order;
  final String? orderId;
  final bool myanmar;
  final ValueChanged<bool> onLanguageChanged;
  const PushedEscrowScreen({
    required this.l10n,
    required this.order,
    required this.orderId,
    required this.myanmar,
    required this.onLanguageChanged,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    // Live language (Gary 2026-12-19): rebuild in place when
    // the toggle flips — never pop the chat route.
    final scope = LanguageScope.maybeOf(context);
    final liveL10n = scope?.l10n ?? l10n;
    final liveMyanmar = scope?.myanmar ?? myanmar;
    return Scaffold(
      // Keyboard handling is manual in EscrowScreen (bottom
      // viewInsets padding + compact card). With the default
      // resize, Flutter Web/PWA does not reliably report the
      // keyboard inset to the body, so the keyboard covered the
      // chat input/messages on Gary's phone.
      resizeToAvoidBottomInset: false,
      appBar: TpAppBar(
        l10n: liveL10n,
        myanmar: liveMyanmar,
        onLanguageChanged: onLanguageChanged,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child:
              EscrowScreen(l10n: liveL10n, order: order, orderId: orderId),
        ),
      ),
    );
  }
}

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

class _EscrowScreenState extends State<EscrowScreen>
    with WidgetsBindingObserver {
  bool _notified = false;
  bool _pinging = false;
  Timer? _notifyTimer;
  Timer? _countdownTimer;
  bool _expiring = false;
  // Optimistic landing has no createdAt until the persist
  // lands; the countdown then runs from screen-open (display
  // only — expiry itself needs the real createdAt).
  DateTime _openedAt = DateTime.now();
  Timer? _scrollTimer;
  final _chatController = TextEditingController();
  final _chatFocusNode = FocusNode();
  final _scrollController = ScrollController();

  /// Status after Admin Gary closes the order in this screen
  /// (the passed-in [Order] is a snapshot; the list re-reads
  /// Firestore, this screen updates locally on success).
  String? _statusOverride;

  /// Live status from Firestore (watchOrder): another
  /// participant's close/confirm/reject locks or unlocks this
  /// chat immediately for buyer, agent and admin alike.
  String? _liveStatus;
  StreamSubscription<Order?>? _orderSub;
  String? _watchedOrderId;
  bool _closing = false;
  bool _acting = false;
  // Captured in didChangeDependencies: provider lookup via
  // context in dispose() can fail silently, leaving this
  // order 'active' so later messages auto-read and badges
  // cleared without entering the chat (Gary 2026-12-19).
  UnreadBadges? _unreadBadges;
  FcmService? _fcm;
  final List<ChatMessage> _userMessages = [];

  /// Messages already shown: when the count grows (a new message
  /// arrived), the messages list auto-scrolls to the bottom so
  /// the latest message is visible above the pinned input.
  int _lastMessageCount = 0;

  Order? get _order => widget.order;

  /// Live language: switching inside the chat rebuilds in
  /// place (route + chat state preserved), never pops.
  L10n get _l10n => LanguageScope.l10nOf(context, widget.l10n);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _chatFocusNode.addListener(_onChatFocusChanged);
    _resetForOrder();
    _startCountdown();
  }

  /// Keyboard opening/closing changes the metrics: keep the
  /// latest message visible above the input once the keyboard
  /// animation settles.
  @override
  void didChangeMetrics() {
    _scrollToBottomSoon();
  }

  void _onChatFocusChanged() {
    if (_chatFocusNode.hasFocus) _scrollToBottomSoon();
  }

  void _scrollToBottomSoon() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
    _scrollTimer?.cancel();
    _scrollTimer = Timer(const Duration(milliseconds: 350), () {
      if (mounted) _scrollToBottom();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _watchLiveOrder();
    _markChatActive();
  }

  /// Entering this chat reads it: card/tab/app-icon unread
  /// badges and this order's bell notifications clear, and
  /// messages/notifications arriving while open stay read
  /// (Gary 2026-12-19). Guarded provider lookups — isolated
  /// tests may not register them.
  void _markChatActive() {
    final orderId = widget.orderId;
    try {
      _unreadBadges = context.read<UnreadBadges?>();
    } catch (_) {}
    try {
      _fcm = context.read<FcmService?>();
    } catch (_) {}
    _unreadBadges?.setActiveOrder(orderId);
    _fcm?.activeOrderId = orderId;
    if (orderId != null) _fcm?.markOrderRead(orderId);
  }

  void _clearChatActive() {
    if (_unreadBadges?.activeOrderId == widget.orderId) {
      _unreadBadges?.setActiveOrder(null);
    }
    if (_fcm?.activeOrderId == widget.orderId) _fcm?.activeOrderId = null;
  }

  void _watchLiveOrder() {
    final orderId = widget.orderId;
    if (orderId == null || orderId == _watchedOrderId) return;
    _watchedOrderId = orderId;
    _orderSub?.cancel();
    final orders = _ordersService;
    if (orders == null) return;
    _orderSub = orders.watchOrder(orderId).listen((live) {
      if (!mounted || live == null) return;
      if (live.status != _liveStatus) {
        setState(() {
          _liveStatus = live.status;
          _statusOverride = null;
          if (_isFinal) _chatFocusNode.unfocus();
        });
      }
    }, onError: (_) {
      // Stream failure must not crash chat; snapshot status
      // remains as fallback.
    });
  }

  @override
  void didUpdateWidget(covariant EscrowScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Order id may arrive after optimistic landing.
    _watchLiveOrder();
    if (oldWidget.orderId != widget.orderId) _markChatActive();
    // A new order (different listing / direction / amount) resets
    // the chat. The order id arriving later — the background
    // persist finishing after the optimistic landing — does NOT
    // reset anything: the trade is the same, only its Firestore
    // id arrived. Typed messages from the local-only window
    // survive it.
    if (oldWidget.order?.listing.id != widget.order?.listing.id ||
        oldWidget.order?.direction != widget.order?.direction ||
        oldWidget.order?.amount != widget.order?.amount ||
        oldWidget.order?.payMmk != widget.order?.payMmk) {
      _resetForOrder();
    } else if (oldWidget.order?.status != widget.order?.status) {
      // Fresher snapshot from the list wins over a local override.
      _statusOverride = null;
    }
  }

  void _resetForOrder() {
    _statusOverride = null;
    _liveStatus = null;
    _watchedOrderId = null;
    _closing = false;
    _acting = false;
    _notified = false;
    _expiring = false;
    _openedAt = DateTime.now();
    _notifyTimer?.cancel();
    _userMessages.clear();
    _lastMessageCount = 0;
    // A new order always lands with the latest messages visible:
    // the messages list is a bounded scroll region (the escrow
    // card fixed above it, the input pinned below), so reset
    // means jumping to the bottom, not the top.
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
  }

  /// Jump the messages list to the latest message (bottom).
  /// No-op when the list is not laid out yet or its content
  /// fits without scrolling.
  void _scrollToBottom() {
    if (!_scrollController.hasClients) return;
    final max = _scrollController.position.maxScrollExtent;
    if (_scrollController.offset != max) _scrollController.jumpTo(max);
  }

  @override
  void dispose() {
    _clearChatActive();
    WidgetsBinding.instance.removeObserver(this);
    _chatFocusNode.removeListener(_onChatFocusChanged);
    _chatFocusNode.dispose();
    _notifyTimer?.cancel();
    _countdownTimer?.cancel();
    _scrollTimer?.cancel();
    _chatController.dispose();
    _scrollController.dispose();
    super.dispose();
  }


  /// Order countdown (Gary 2026-12-19: money 30 min, account
  /// 2 hours): tick every second while the order is in an
  /// expirable status; at zero, whoever is viewing cancels it
  /// (rules verify elapsed time server-side). Paid/disputed
  /// never auto-cancel — no countdown, admin close only.
  void _startCountdown() {
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !OrdersService.isExpirableStatus(_status)) return;
      setState(() {});
      _expireIfNeeded();
    });
    // Also check immediately on open (order may already be
    // past the window when the chat is opened).
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _expireIfNeeded());
  }

  Duration get _orderRemaining {
    final created = _order?.createdAt ?? _openedAt;
    return OrdersService.orderRemaining(created, type: _order?.type) ??
        Duration.zero;
  }

  String get _countdownText =>
      OrdersService.formatCountdown(_orderRemaining);

  Future<void> _expireIfNeeded() async {
    final order = _order;
    final orderId = widget.orderId;
    if (_expiring ||
        order == null ||
        orderId == null ||
        !OrdersService.isExpirableStatus(_status) ||
        order.createdAt == null ||
        !OrdersService.isOrderWindowExpired(order.createdAt,
            type: order.type)) {
      return;
    }
    _expiring = true;
    final orders = _ordersService;
    if (orders == null) {
      _expiring = false;
      return;
    }
    // Live status wins over the snapshot; paid/disputed since
    // this screen opened no longer expire (guard above).
    final cancelled = await orders
        .expireOrderIfNeeded(order.copyWith(id: orderId, status: _status));
    if (!mounted) return;
    if (!cancelled) _expiring = false;
    if (cancelled) {
      setState(() {
        _statusOverride = 'cancelled';
        _userMessages.add(_systemLine(
            _l10n(order.isAccount
                ? 'orderExpiredAccount'
                : 'orderExpired'),
            withActor: true));
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_l10n(order.isAccount
              ? 'orderExpiredAccount'
              : 'orderExpired'))));
    }
  }

  /// The order's numbers are fixed at order creation — the
  /// escrow card shows them read-only and never recomputes them
  /// from typed input. All money below comes from the order's
  /// own getters (exchange / fee / total), so the card, the chat
  /// summary line and the order card agree exactly.

  String _summaryLine(CurrencyRate? rate) {
    final order = _order!;
    final l10n = _l10n;
    if (order.isAccount) {
      return '${l10n('orderSummary')}: ${order.title} • '
          '${order.platform} • ${l10n('total')} '
          '${formatMmk(order.totalMmkValue)} MMK';
    }
    final dir = order.direction == 'buy' ? l10n('buy') : l10n('sell');
    // Buy shows the foreign the user receives; Sell the foreign
    // the user sells.
    final amountText = order.direction == 'buy'
        ? formatForeign(order.receiveForeign)
        : formatForeign(order.amount);
    return '${l10n('orderSummary')}: $dir $amountText '
        '${order.listing.currency} • '
        '${order.rateText(rate!)} • '
        // Sell: the total is the NET amount the user receives
        // (fee already deducted), so it is labelled as such.
        '${order.direction == 'sell' ? l10n('totalYouWillReceive') : l10n('total')} '
        '${formatMmk(order.totalMmkValue)} MMK';
  }

  /// The two system lines every chat starts with: the order
  /// summary and the admin line. (No KPay number is invented —
  /// the admin line is a UI string; the number arrives in the
  /// chat from Admin Gary himself.)
  /// An app-generated LOCAL system line (audit C4): marked
  /// isSystem and stamped with the acting user's senderId, but
  /// NEVER written to Firestore — client-written system lines
  /// are exactly the impersonation vector, so the rules must
  /// reject isSystem:true from clients and only server-written
  /// lines may carry it in the database. These lines render
  /// from local state only (empty time, no doc id).
  ChatMessage _systemLine(String text,
          {bool isAdmin = false, bool withActor = false}) =>
      ChatMessage(text, false, '',
          isAdmin: isAdmin,
          isSystem: true,
          senderId: withActor ? _myUid : null);

  List<ChatMessage> _systemMessages(CurrencyRate? rate) {
    final order = _order;
    // Agent-confirm step (Gary 2026-12-18): until the agent /
    // seller confirms the price the buyer must NOT pay. After
    // confirmation the pay instructions appear.
    final waiting = _status == 'pending_agent';
    if (order != null && order.isAccount) {
      // Account flow, spelled out in chat: seller confirms,
      // buyer pays Admin, seller delivers after admin confirms
      // receipt, buyer secures the account, admin releases.
      return [
        _systemLine(_summaryLine(rate)),
        if (waiting)
          _systemLine(_l10n('waitingAgentConfirm'))
        else ...[
          _systemLine(_l10n('agentConfirmedPayNow'), isAdmin: true),
          _systemLine(_l10n('accountEscrowNote')),
        ],
      ];
    }
    return [
      _systemLine(_summaryLine(rate)),
      if (waiting)
        _systemLine(_l10n('waitingAgentConfirm'))
      else
        _systemLine(_l10n('adminWillSendKpay'), isAdmin: true),
    ];
  }

  /// Only the agent/seller on this order may confirm/reject
  /// (Gary 2026-12-18: agent only — NOT admin, NOT buyer; if
  /// Gary is the agent on his own listing he sees them as the
  /// agent). Only while waiting, only a persisted order.
  /// Admin keeps the separate Close button.
  bool get _canConfirmReject =>
      _status == 'pending_agent' &&
      widget.orderId != null &&
      _order != null &&
      _myUid == _order!.resolvedAgentId;

  Future<void> _confirmOrReject(bool confirm) async {
    final orderId = widget.orderId;
    if (orderId == null || _acting) return;
    final l10n = _l10n;
    setState(() => _acting = true);
    try {
      final orders = _ordersService;
      if (orders == null) throw StateError('Orders are not available.');
      await orders.updateOrderStatus(
          orderId, confirm ? 'pending_payment' : 'cancelled');
      if (!mounted) return;
      setState(() {
        _statusOverride = confirm ? 'pending_payment' : 'cancelled';
        _acting = false;
        _userMessages.add(_systemLine(
            confirm
                ? l10n('agentConfirmedPayNow')
                : l10n('orderRejected'),
            withActor: true));
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              confirm ? l10n('priceConfirmed') : l10n('orderRejected'))));
    } catch (e) {
      if (!mounted) return;
      setState(() => _acting = false);
      final code = e is FirebaseException ? ' (${e.code})' : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${l10n('somethingWentWrong')}$code')),
      );
    }
  }

  /// Step button for THIS viewer at THIS status (Gary
  /// 2026-12-19): buyer paid -> admin received -> agent/seller
  /// sent/handed over -> buyer received. Only the exact party
  /// sees it; admin Close stays separate. From 'paid' on the
  /// order never auto-cancels.
  ({String key, String labelKey, String bodyKey, String doneKey, String to})?
      get _stepButton {
    final order = _order;
    if (order == null || widget.orderId == null) return null;
    final uid = _myUid;
    switch (_status) {
      case 'pending_payment':
        if (uid != null && uid == order.buyerId) {
          return (
            key: 'stepPaidButton',
            labelKey: 'stepPaid',
            bodyKey: 'stepPaidBody',
            doneKey: 'stepPaidDone',
            to: 'paid',
          );
        }
      case 'paid':
        if (_auth?.isAdmin == true) {
          return (
            key: 'stepPaymentReceivedButton',
            labelKey: 'stepPaymentReceived',
            bodyKey: 'stepPaymentReceivedBody',
            doneKey: 'stepPaymentReceivedDone',
            to: 'confirmed',
          );
        }
      case 'confirmed':
        if (uid != null && uid == order.resolvedAgentId) {
          return order.isAccount
              ? (
                  key: 'stepSentButton',
                  labelKey: 'stepAccountHandedOver',
                  bodyKey: 'stepAccountHandedOverBody',
                  doneKey: 'stepAccountHandedOverDone',
                  to: 'agent_sent',
                )
              : (
                  key: 'stepSentButton',
                  labelKey: 'stepSent',
                  bodyKey: 'stepSentBody',
                  doneKey: 'stepSentDone',
                  to: 'agent_sent',
                );
        }
      case 'agent_sent':
        if (uid != null && uid == order.buyerId) {
          return (
            key: 'stepReceivedButton',
            labelKey: 'stepReceived',
            bodyKey: 'stepReceivedBody',
            doneKey: 'stepReceivedDone',
            to: 'completed',
          );
        }
    }
    return null;
  }

  Future<void> _doStep() async {
    final step = _stepButton;
    final orderId = widget.orderId;
    if (step == null || orderId == null || _acting) return;
    final l10n = _l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n(step.labelKey),
            style: const TextStyle(height: kMyLineHeight)),
        content: Text(l10n(step.bodyKey),
            style: const TextStyle(height: kMyLineHeight)),
        actions: [
          TextButton(
            key: const ValueKey('stepCancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n('cancel')),
          ),
          FilledButton(
            key: const ValueKey('stepConfirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n(step.labelKey),
                style: const TextStyle(height: kMyLineHeight)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _acting = true);
    try {
      final orders = _ordersService;
      if (orders == null) throw StateError('Orders are not available.');
      await orders.updateOrderStatus(orderId, step.to);
      if (!mounted) return;
      setState(() {
        _statusOverride = step.to;
        _acting = false;
        _userMessages
            .add(_systemLine(l10n(step.doneKey), withActor: true));
      });
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n(step.doneKey))));
    } catch (e) {
      if (!mounted) return;
      setState(() => _acting = false);
      final code = e is FirebaseException ? ' (${e.code})' : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${l10n('somethingWentWrong')}$code')),
      );
    }
  }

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

  String? get _myUid => _auth?.uid;

  OrdersService? get _ordersService {
    try {
      return context.read<OrdersService?>();
    } catch (_) {
      return null;
    }
  }

  String get _status =>
      _liveStatus ?? _statusOverride ?? _order?.status ?? 'pending_agent';

  bool get _isFinal =>
      _status == 'completed' ||
      _status == 'cancelled' ||
      _status == 'refunded';

  /// Only Admin Gary may close, only a real (persisted) order,
  /// and only while it is still open. While disputed the
  /// resolve row (Completed/Cancelled/Refunded) replaces the
  /// plain Close button, so the outcome is always explicit —
  /// Close-to-completed must never silently mark a refunded
  /// account sold (re-audit dispute freeze).
  bool get _canClose =>
      _auth?.isAdmin == true &&
      widget.orderId != null &&
      !_isFinal &&
      _status != 'disputed';

  /// Admin dispute resolution: only admin, only disputed,
  /// only a persisted order.
  bool get _canResolveDispute =>
      _auth?.isAdmin == true &&
      widget.orderId != null &&
      _status == 'disputed';

  /// Admin cancel for an open NON-disputed order after payment
  /// (paid/confirmed — mirrors canTransition; before payment
  /// the buyer/agent/expiry exits cover it, and agent_sent
  /// goes through dispute/close so a delivered trade is never
  /// cancelled out from under the buyer).
  bool get _canAdminCancel =>
      _auth?.isAdmin == true &&
      widget.orderId != null &&
      (_status == 'paid' || _status == 'confirmed');

  /// Admin close: confirm first, then completed via
  /// OrdersService (rules: admin may close any open order).
  /// Failure is visible with the Firebase error code — never a
  /// silent local-only close.
  Future<void> _closeOrder() async {
    final orderId = widget.orderId;
    if (orderId == null || _closing) return;
    final l10n = _l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n('closeOrderConfirmTitle'),
            style: const TextStyle(height: kMyLineHeight)),
        content: Text(l10n('closeOrderConfirmBody'),
            style: const TextStyle(height: kMyLineHeight)),
        actions: [
          TextButton(
            key: const ValueKey('closeOrderCancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n('cancel')),
          ),
          FilledButton(
            key: const ValueKey('closeOrderConfirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n('closeOrder')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _closing = true);
    try {
      final orders = _ordersService;
      if (orders == null) throw StateError('Orders are not available.');
      await orders.updateOrderStatus(orderId, 'completed');
      if (!mounted) return;
      setState(() {
        _statusOverride = 'completed';
        _closing = false;
      });
      _chatFocusNode.unfocus();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n('orderClosed'))),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _closing = false);
      final code = e is FirebaseException ? ' (${e.code})' : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${l10n('somethingWentWrong')}$code')),
      );
    }
  }

  /// Dispute path (audit M9, re-audit freeze fix): any
  /// participant (buyer, agent / seller, admin) may raise a
  /// dispute only AFTER payment (paid/confirmed/agent_sent) —
  /// mirrors OrdersService.canTransition. Before payment the
  /// exits are agent reject / buyer cancel / expiry; a
  /// pre-payment dispute froze auto-cancel and could pin an
  /// account listing reserved forever. Admin Gary resolves
  /// from 'disputed' with the explicit resolve row.
  bool get _canDispute {
    final order = _order;
    if (order == null || widget.orderId == null) return false;
    const disputable = {
      'paid',
      'confirmed',
      'agent_sent',
    };
    if (!disputable.contains(_status)) return false;
    final uid = _myUid;
    return _auth?.isAdmin == true ||
        (uid != null &&
            (uid == order.buyerId || uid == order.resolvedAgentId));
  }

  Future<void> _raiseDispute() async {
    final orderId = widget.orderId;
    if (orderId == null || _acting) return;
    final l10n = _l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n('disputeConfirmTitle'),
            style: const TextStyle(height: kMyLineHeight)),
        content: Text(l10n('disputeConfirmBody'),
            style: const TextStyle(height: kMyLineHeight)),
        actions: [
          TextButton(
            key: const ValueKey('disputeCancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n('cancel')),
          ),
          FilledButton(
            key: const ValueKey('disputeConfirm'),
            style: FilledButton.styleFrom(
                backgroundColor: TpColors.red),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n('raiseDispute'),
                style: const TextStyle(height: kMyLineHeight)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _acting = true);
    try {
      final orders = _ordersService;
      if (orders == null) throw StateError('Orders are not available.');
      await orders.updateOrderStatus(orderId, 'disputed');
      if (!mounted) return;
      setState(() {
        _statusOverride = 'disputed';
        _acting = false;
        _userMessages
            .add(_systemLine(l10n('disputeRaised'), withActor: true));
      });
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n('disputeRaised'))));
    } catch (e) {
      if (!mounted) return;
      setState(() => _acting = false);
      final code = e is FirebaseException ? ' (${e.code})' : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${l10n('somethingWentWrong')}$code')),
      );
    }
  }

  /// Admin resolve / cancel with an explicit confirm dialog
  /// per outcome. [to] is 'completed' | 'cancelled' |
  /// 'refunded'; labels/bodies differ for account orders
  /// (completed = sold, cancelled/refunded = listing returns
  /// to active via the status function).
  Future<void> _adminResolve(String to) async {
    final orderId = widget.orderId;
    final order = _order;
    if (orderId == null || order == null || _acting) return;
    final l10n = _l10n;
    final account = order.isAccount;
    final (labelKey, bodyKey, doneKey) = switch (to) {
      'completed' => (
          account ? 'resolveCompletedAccount' : 'resolveCompleted',
          account
              ? 'resolveCompletedAccountBody'
              : 'resolveCompletedBody',
          'orderClosed',
        ),
      'refunded' => (
          account ? 'resolveRefundedAccount' : 'resolveRefunded',
          account
              ? 'resolveRefundedAccountBody'
              : 'resolveRefundedBody',
          'orderRefunded',
        ),
      _ => (
          account ? 'resolveCancelledAccount' : 'resolveCancelled',
          account
              ? 'resolveCancelledAccountBody'
              : 'resolveCancelledBody',
          'orderCancelled',
        ),
    };
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n(labelKey),
            style: const TextStyle(height: kMyLineHeight)),
        content: Text(l10n(bodyKey),
            style: const TextStyle(height: kMyLineHeight)),
        actions: [
          TextButton(
            key: const ValueKey('resolveCancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n('cancel')),
          ),
          FilledButton(
            key: const ValueKey('resolveConfirm'),
            style: FilledButton.styleFrom(
                backgroundColor:
                    to == 'completed' ? TpColors.green : TpColors.red),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n(labelKey),
                style: const TextStyle(height: kMyLineHeight)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _acting = true);
    try {
      final orders = _ordersService;
      if (orders == null) throw StateError('Orders are not available.');
      await orders.updateOrderStatus(orderId, to);
      if (!mounted) return;
      setState(() {
        _statusOverride = to;
        _acting = false;
        _userMessages
            .add(_systemLine(l10n(doneKey), withActor: true));
      });
      _chatFocusNode.unfocus();
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n(doneKey))));
    } catch (e) {
      if (!mounted) return;
      setState(() => _acting = false);
      final code = e is FirebaseException ? ' (${e.code})' : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${l10n('somethingWentWrong')}$code')),
      );
    }
  }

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
    // Labels are derived from the sender's ROLE in this trade,
    // never trusted from the stored name (audit C4): admin is
    // always "Admin Gary", agent is the listing name, and a
    // buyer name that impersonates Admin/TrustPay (forged via
    // direct API) renders as plain "Buyer".
    final label = msg.senderRole == 'admin'
        ? _l10n('adminLabel')
        : msg.senderRole == 'agent'
            ? order.listing.agentName
            : safeDisplayName(msg.senderName, fallback: _l10n('buyer'));
    return ChatMessage(
      msg.text,
      fromMe,
      msg.time,
      isAdmin: msg.senderRole == 'admin',
      id: msg.id,
      senderId: msg.senderId,
      senderRole: msg.senderRole,
      senderName: (fromMe && msg.senderRole != 'admin') ? null : label,
      createdAt: msg.createdAt,
      // A remote message NEVER renders as a system line, even
      // if a forged doc carries isSystem:true (audit C4).
      isSystem: false,
    );
  }

  Future<void> _sendMessage() async {
    if (_isFinal) return;
    final text = _chatController.text.trim();
    if (text.isEmpty) return;
    _chatController.clear();
    final orderId = widget.orderId;
    final order = _order;
    if (orderId != null) {
      // A real order: the message MUST reach Firestore or the
      // other participants never see it. Any failure (signed
      // out, no chat service, rules rejection, offline) is
      // surfaced and the typed text restored — never a silent
      // local-only bubble that looks delivered.
      try {
        final uid = _myUid;
        final chat = _chatService;
        if (order == null || uid == null || chat == null) {
          throw StateError('Chat is not available.');
        }
        final auth = _auth;
        // Own name only: displayName ?? generic label (never email)
        // by trade role — exactly what the rules' isOwnName
        // accepts (audit C4/H4). Never the listing's agentName
        // (a legacy typed shop name would be denied) and never
        // a localized label. ChatService re-screens and stamps
        // the admin literal itself.
        final role = _myTradeRole(order, uid);
        final name = role == 'admin'
            ? 'Admin'
            : ownDisplayName(
                displayName: auth?.currentDisplayName,
                fallback: role == 'agent' ? 'Agent' : 'Buyer');
        await chat.sendMessage(
          orderId,
          senderId: uid,
          senderRole: role,
          senderName: name,
          text: text,
        );
        // Sent: the remote stream shows it. Nothing local to add.
        return;
      } catch (e) {
        if (!mounted) return;
        _chatController.text = text;
        _chatController.selection =
            TextSelection.collapsed(offset: text.length);
        final code = e is FirebaseException ? ' (${e.code})' : '';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content:
                  Text('${_l10n('somethingWentWrong')}$code')),
        );
        return;
      }
    }
    // No order id yet (local-only degraded chat): local bubble.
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
  /// Real ping (Gary 2026-12-19: the bell was local-only and
  /// nothing arrived). Writes a ping doc via OrdersService;
  /// the notifyPing function sends FCM + Telegram to the other
  /// participants. Success / cooldown / failure are all shown
  /// honestly — never a fake "sent".
  Future<void> _notify() async {
    final orderId = widget.orderId;
    if (_pinging) return;
    if (orderId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_l10n('pingFailed'))));
      return;
    }
    setState(() => _pinging = true);
    try {
      final orders = _ordersService;
      if (orders == null) throw StateError('Orders unavailable');
      final result = await orders.sendPing(orderId);
      if (!mounted) return;
      if (result == 'cooldown') {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(_l10n('pingCooldown'))));
        return;
      }
      setState(() {
        _notified = true;
        _userMessages
            .add(_systemLine(_l10n('youNotified'), withActor: true));
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_l10n('notiSent'))),
      );
      _notifyTimer?.cancel();
      _notifyTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _notified = false);
      });
    } catch (e) {
      if (!mounted) return;
      final code = e is FirebaseException ? ' (${e.code})' : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${_l10n('pingFailed')}$code')),
      );
    } finally {
      if (mounted) setState(() => _pinging = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final order = _order;
    if (order == null) return _emptyState();
    // Account orders are priced in MMK — no exchange rate.
    final rate = order.isAccount
        ? null
        : context.watch<RatesStore>().rateFor(order.listing.currency);
    if (!order.isAccount && rate == null) return _emptyState();
    final l10n = _l10n;
    // Keyboard-safe layout (Gary's phone: keyboard covered the
    // chat text). The pushed Scaffold does not resize; instead
    // the whole column is padded up by the keyboard inset, so
    // the input always sits directly above the keyboard. When
    // the keyboard is open — or the visual viewport has shrunk
    // (Flutter Web/PWA may resize instead of reporting an
    // inset) — the escrow card collapses to a compact summary
    // (amount/total/status stay visible) and the chat header
    // hides, so the messages area keeps real height and the
    // latest message stays visible. Escrow card on top, chat
    // below, input pinned at the bottom as before.
    final media = MediaQuery.of(context);
    final keyboardInset = media.viewInsets.bottom;
    final compact = keyboardInset > 0 || media.size.height < 620;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboardInset),
      child: Column(
        children: [
          _escrowCard(order, rate, l10n, compact: compact),
          if (order.isAccount && !compact) _checklistCard(l10n),
          Expanded(child: _chatSection(order, rate, l10n, compact: compact)),
        ],
      ),
    );
  }

  /// Handover checklist pinned above the chat (Gary 2026-12-19:
  /// as a chat system line it scrolled out of sight). Always
  /// visible/findable on account orders; tap to expand.
  Widget _checklistCard(L10n l10n) {
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      elevation: 0,
      color: TpColors.goldLight,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: TpColors.gold),
      ),
      child: ExpansionTile(
        key: const ValueKey('handoverChecklist'),
        leading: const Icon(Icons.checklist, color: TpColors.gold),
        title: Text(l10n('handoverChecklist'),
            style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                height: kMyLineHeight)),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 180),
            child: SingleChildScrollView(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(l10n('accountSecureNote'),
                    style: const TextStyle(
                        fontSize: 13, height: kMyLineHeight)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyState() {
    final l10n = _l10n;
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
  Widget _chatSection(Order order, CurrencyRate? rate, L10n l10n,
      {bool compact = false}) {
    final orderId = widget.orderId;
    final chat = _chatService;
    if (orderId == null || chat == null) {
      // Local-only chat (no order in Firestore yet): the two
      // system lines plus whatever the user typed.
      return _chatCard(
          order, l10n, [..._systemMessages(rate), ..._userMessages],
          compact: compact);
    }
    return StreamBuilder<List<ChatMessage>>(
      stream: chat.watchMessages(orderId),
      builder: (context, snapshot) {
        final remote = snapshot.data ?? const <ChatMessage>[];
        return _chatCard(
          order,
          l10n,
          [
            ..._systemMessages(rate),
            ...remote.map((m) => _displayMessage(m, order)),
            // Local lines (e.g. the notify confirmation) stay
            // visible below the shared history.
            ..._userMessages,
          ],
          // A stream error (permission-denied, offline) must not
          // look like an empty chat — say so in the card.
          loadError: snapshot.hasError,
          compact: compact,
        );
      },
    );
  }

  Widget _chatCard(Order order, L10n l10n, List<ChatMessage> messages,
      {bool loadError = false, bool compact = false}) {
    // New messages arrived: scroll the messages list to the
    // latest one (after layout, so maxScrollExtent is known).
    // The list is the only scrollable part — the escrow card
    // above and the input below never move.
    if (messages.length > _lastMessageCount) {
      _lastMessageCount = messages.length;
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
    }
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      elevation: 0,
      color: TpColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: TpColors.border),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) => Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header + participant chips hide while the keyboard
            // is open, or when the escrow card leaves the chat
            // too little height (long Myanmar escrow labels +
            // Confirm/Close buttons): every pixel goes to the
            // messages and input instead of overflowing.
            if (!compact && constraints.maxHeight > 190) ...[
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
                _participantChip(
                    order.isAccount
                        ? Icons.person_outline
                        : Icons.storefront,
                    order.listing.agentName,
                    TpColors.green,
                    verified: order.listing.agentVerified),
                _participantChip(
                    Icons.shield, l10n('adminLabel'), TpColors.red),
              ],
            ),
            ],
            if (loadError) ...[
              const SizedBox(height: 8),
              Text(
                l10n('somethingWentWrong'),
                key: const ValueKey('chatLoadError'),
                style: const TextStyle(
                    fontSize: 12.5,
                    color: TpColors.red,
                    height: kMyLineHeight),
              ),
            ],
            const SizedBox(height: 10),
            // Bounded scroll region: when many messages arrive,
            // only this list scrolls — the card above and the
            // input below stay put, and the page never grows.
            Expanded(
              child: ListView(
                controller: _scrollController,
                children: messages.map((msg) => _bubble(msg)).toList(),
              ),
            ),
            const SizedBox(height: 8),
            if (_isFinal) ...[
              Container(
                key: const ValueKey('chatClosedLine'),
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: TpColors.goldLight,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  l10n('chatClosed'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: TpColors.blueDark,
                      height: kMyLineHeight),
                ),
              ),
              const SizedBox(height: 8),
            ],
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('chatInput'),
                    controller: _chatController,
                    focusNode: _chatFocusNode,
                    enabled: !_isFinal,
                    onTap: _scrollToBottomSoon,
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
                  key: const ValueKey('chatSendButton'),
                  onTap: _isFinal ? null : _sendMessage,
                  borderRadius: BorderRadius.circular(18),
                  child: CircleAvatar(
                    radius: 18,
                    backgroundColor:
                        _isFinal ? TpColors.muted : TpColors.blue,
                    child:
                        const Icon(Icons.send, size: 16, color: Colors.white),
                  ),
                ),
              ],
            ),
          ],
        ),
        ),
      ),
    );
  }

  Widget _participantChip(IconData icon, String label, Color color,
      {bool verified = false}) {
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
          if (verified) ...[
            const SizedBox(width: 3),
            GreenMark(_l10n),
          ],
        ],
      ),
    );
  }

  Widget _bubble(ChatMessage msg) {
    final isMe = msg.fromMe;
    // System style is for LOCAL app-generated lines only
    // (isSystem + no timestamp); remote messages always render
    // as ordinary bubbles (audit C4).
    final isSystem = !isMe && msg.isSystem && msg.time.isEmpty;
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
                      size: 14, color: TpColors.red),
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
    final isAdminMsg = msg.senderRole == 'admin' || msg.isAdmin;
    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        key: isAdminMsg ? const ValueKey('adminChatBubble') : null,
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: const BoxConstraints(maxWidth: 280),
        decoration: BoxDecoration(
          // Admin messages: pale-red box + red border, clearly
          // different from buyer (grey) / own (blue) bubbles.
          color: isAdminMsg
              ? const Color(0xFFFEE2E2)
              : isMe
                  ? TpColors.blue
                  : TpColors.bg,
          border: isAdminMsg
              ? Border.all(color: TpColors.red, width: 1.2)
              : null,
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
            if (isAdminMsg) ...[
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.shield, size: 13, color: TpColors.red),
                  const SizedBox(width: 4),
                  Text(
                    _l10n('adminLabel'),
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: TpColors.red,
                      height: kMyLineHeight,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Container(
                    key: const ValueKey('adminRedMark'),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: TpColors.red,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'ADMIN',
                      style: TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
            ] else if (!isMe && msg.senderName != null) ...[
              Text(
                msg.senderName!,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: TpColors.muted,
                  height: kMyLineHeight,
                ),
              ),
              const SizedBox(height: 2),
            ],
            Text(
              msg.text,
              style: TextStyle(
                fontSize: 13,
                color: (isMe && !isAdminMsg) ? Colors.white : TpColors.text,
                height: kMyLineHeight,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              msg.time,
              style: TextStyle(
                fontSize: 10,
                color: (isMe && !isAdminMsg) ? Colors.white70 : TpColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The escrow card: the order's numbers are LOCKED — the amount
  /// is read-only text, fixed at order creation (no editable
  /// field). Fee and total come from the order's fixed values,
  /// never recomputed from typed input. Rows: rate, amount,
  /// fee (1%), receive (Buy only), total. No Pay button, no
  /// min/max range — payment confirmation happens in the chat
  /// with Admin Gary.
  Widget _escrowCard(Order order, CurrencyRate? rate, L10n l10n,
      {bool compact = false}) {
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
                Flexible(
                  child: Text(
                      order.isAccount ? order.title : l10n('escrowOrder'),
                      softWrap: true,
                      style: Theme.of(context).textTheme.titleSmall),
                ),
                const SizedBox(width: 6),
                _statusChip(l10n),
                if (_canClose) ...[
                  const SizedBox(width: 6),
                  FilledButton.icon(
                    key: const ValueKey('closeOrderButton'),
                    onPressed: _closing ? null : _closeOrder,
                    style: FilledButton.styleFrom(
                      backgroundColor: TpColors.green,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.check_circle_outline, size: 15),
                    label: Text(l10n('closeOrder'),
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            height: kMyLineHeight)),
                  ),
                ],
              ],
            ),
            // Countdown at the TOP of the card (money 30 min /
            // account 2 hours), buyer/agent/admin alike, in
            // expirable statuses only. Paid/disputed show the
            // no-auto-cancel note instead (Gary 2026-12-19).
            if (OrdersService.isExpirableStatus(_status)) ...[
              const SizedBox(height: 8),
              Row(
                key: const ValueKey('orderCountdown'),
                children: [
                  const Icon(Icons.timer_outlined,
                      size: 16, color: TpColors.red),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${l10n('orderExpiresIn')} $_countdownText',
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: TpColors.red,
                          height: kMyLineHeight),
                    ),
                  ),
                ],
              ),
            ] else if (_status == 'paid' ||
                _status == 'confirmed' ||
                _status == 'agent_sent' ||
                _status == 'disputed') ...[
              const SizedBox(height: 8),
              Row(
                key: const ValueKey('orderNoAutoCancel'),
                children: [
                  const Icon(Icons.shield_outlined,
                      size: 16, color: TpColors.green),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      l10n('orderNoAutoCancel'),
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: TpColors.green,
                          height: kMyLineHeight),
                    ),
                  ),
                ],
              ),
            ],
            if (compact) ...[
              // Keyboard open: one compact line — direction,
              // amount and total stay visible, detail rows return
              // when the keyboard closes.
              const SizedBox(height: 6),
              Text(
                order.isAccount
                    ? '${order.title} · ${l10n('total')} '
                        '${formatMmk(total)} MMK'
                    : '${isBuy ? l10n('buy') : l10n('sell')} '
                        '${isBuy ? formatForeign(order.receiveForeign) : formatForeign(order.amount)} '
                        '${listing.currency} · ${l10n('total')} '
                        '${formatMmk(total)} MMK',
                key: const ValueKey('escrowCompactSummary'),
                style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    height: kMyLineHeight),
              ),
            ] else if (order.isAccount) ...[
            // Account card: title, price, fee, total only — no rate.
            const SizedBox(height: 10),
            _moneyRow(order.platform, l10n('price'),
                '${formatMmk(exchange)} MMK'),
            _moneyRow(l10n('fee'), '1%', '${formatMmk(fee)} MMK'),
            const Divider(height: 16),
            _moneyRow(l10n('total'), l10n('payTo'),
                '${formatMmk(total)} MMK',
                bold: true),
            ] else ...[
            const SizedBox(height: 10),
            _moneyRow(
              l10n('rate'),
              '${isBuy ? l10n('buy') : l10n('sell')} ${listing.currency}',
              order.rateText(rate!),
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
            ],
            if (_canConfirmReject) ...[
              const SizedBox(height: 10),
              Text(
                l10n('waitingAgentConfirm'),
                style: const TextStyle(
                    fontSize: 12.5,
                    color: TpColors.muted,
                    height: kMyLineHeight),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey('agentConfirmButton'),
                      onPressed:
                          _acting ? null : () => _confirmOrReject(true),
                      style: FilledButton.styleFrom(
                        backgroundColor: TpColors.green,
                        minimumSize: const Size(0, 44),
                      ),
                      child: Text(l10n('confirmPrice'),
                          style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              height: kMyLineHeight)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey('agentRejectButton'),
                      onPressed:
                          _acting ? null : () => _confirmOrReject(false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: TpColors.red,
                        side: const BorderSide(color: TpColors.red),
                        minimumSize: const Size(0, 44),
                      ),
                      child: Text(l10n('rejectOrder'),
                          style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              height: kMyLineHeight)),
                    ),
                  ),
                ],
              ),
            ],
            if (_stepButton != null) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: ValueKey(_stepButton!.key),
                  onPressed: _acting ? null : _doStep,
                  style: FilledButton.styleFrom(
                    backgroundColor: TpColors.green,
                    minimumSize: const Size(0, 44),
                  ),
                  child: Text(l10n(_stepButton!.labelKey),
                      style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          height: kMyLineHeight)),
                ),
              ),
            ],
            // Dispute (audit M9) — participant-only, after
            // payment only; hidden while the keyboard compacts
            // the card so chat height is preserved.
            if (!compact && _canDispute) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const ValueKey('disputeButton'),
                  onPressed: _acting ? null : _raiseDispute,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: TpColors.red,
                    side: const BorderSide(color: TpColors.red),
                    minimumSize: const Size(0, 40),
                  ),
                  icon: const Icon(Icons.flag_outlined, size: 16),
                  label: Text(l10n('raiseDispute'),
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          height: kMyLineHeight)),
                ),
              ),
            ],
            // Admin dispute resolution (re-audit): explicit
            // Completed / Cancelled / Refunded, admin only,
            // disputed only. Non-admins never see these.
            if (!compact && _canResolveDispute) ...[
              const SizedBox(height: 10),
              Text(
                l10n('resolveDispute'),
                key: const ValueKey('resolveDisputeTitle'),
                style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: TpColors.red,
                    height: kMyLineHeight),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('resolveCompletedButton'),
                  onPressed:
                      _acting ? null : () => _adminResolve('completed'),
                  style: FilledButton.styleFrom(
                    backgroundColor: TpColors.green,
                    minimumSize: const Size(0, 42),
                  ),
                  child: Text(
                      l10n(order.isAccount
                          ? 'resolveCompletedAccount'
                          : 'resolveCompleted'),
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          height: kMyLineHeight)),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey('resolveCancelledButton'),
                      onPressed: _acting
                          ? null
                          : () => _adminResolve('cancelled'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: TpColors.red,
                        side: const BorderSide(color: TpColors.red),
                        minimumSize: const Size(0, 42),
                      ),
                      child: Text(
                          l10n(order.isAccount
                              ? 'resolveCancelledAccount'
                              : 'resolveCancelled'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              height: kMyLineHeight)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey('resolveRefundedButton'),
                      onPressed: _acting
                          ? null
                          : () => _adminResolve('refunded'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: TpColors.red,
                        side: const BorderSide(color: TpColors.red),
                        minimumSize: const Size(0, 42),
                      ),
                      child: Text(
                          l10n(order.isAccount
                              ? 'resolveRefundedAccount'
                              : 'resolveRefunded'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              height: kMyLineHeight)),
                    ),
                  ),
                ],
              ),
            ],
            // Admin cancel of an open paid/confirmed order
            // (non-disputed): distinct from Close-to-completed.
            if (!compact && _canAdminCancel) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const ValueKey('adminCancelButton'),
                  onPressed:
                      _acting ? null : () => _adminResolve('cancelled'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: TpColors.red,
                    side: const BorderSide(color: TpColors.red),
                    minimumSize: const Size(0, 40),
                  ),
                  icon: const Icon(Icons.cancel_outlined, size: 16),
                  label: Text(l10n('adminCancelOrder'),
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          height: kMyLineHeight)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _statusChip(L10n l10n) {
    final color = _isFinal ? TpColors.green : TpColors.blue;
    return Container(
      key: const ValueKey('orderStatusChip'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        l10n.orderStatus(_status),
        style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: color,
            height: kMyLineHeight),
      ),
    );
  }

  Widget _moneyRow(String label, String left, String right,
      {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        children: [
          Text(label,
              style: TextStyle(
                  fontSize: 13,
                  color: bold ? TpColors.text : TpColors.muted,
                  height: kMyLineHeight)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              left,
              softWrap: true,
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
}
