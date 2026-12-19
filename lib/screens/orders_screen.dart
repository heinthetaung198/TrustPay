import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data.dart';
import '../l10n.dart';
import '../language_scope.dart';
import '../services/auth_service.dart';
import '../services/orders_service.dart';
import '../services/unread_badges.dart';
import '../tp_app_bar.dart';
import '../widgets.dart';
import 'escrow_screen.dart';

/// Orders tab: the list of orders the signed-in user may see,
/// scoped by role (Gary's spec — ALL orders are viewed here):
///
/// - admin: every order (watchAllOrders; the rules allow the
///   admin to read all, so the unfiltered query is provable).
/// - agent: orders where they are the agent PLUS their own
///   orders as buyer, merged and deduped by id, newest first.
/// - user / agent-pending: their own orders as buyer.
/// - signed out: a sign-in prompt, never a crash or a silent
///   empty list.
///
/// The main list shows OPEN orders only (Gary 2026-12-16:
/// closed orders must not clutter the Orders tab). Closed/final
/// orders (completed / cancelled / refunded) live behind the
/// history icon in the header, same role scoping, newest first.
///
/// Tapping an order pushes its escrow chat (PushedEscrowScreen:
/// shared TpAppBar + blue back arrow). Stream errors surface as
/// an error line — a denied query must never look like "no
/// orders".
class OrdersScreen extends StatelessWidget {
  final L10n l10n;
  final bool myanmar;
  final ValueChanged<bool> onLanguageChanged;
  const OrdersScreen({
    required this.l10n,
    required this.myanmar,
    required this.onLanguageChanged,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = LanguageScope.l10nOf(context, this.l10n);
    final myanmar = l10n.my;
    final auth = context.watch<AuthService?>();
    if (auth == null) {
      return _centered(Text(l10n('servicesUnavailable'),
          textAlign: TextAlign.center,
          style: const TextStyle(
              fontSize: 13, color: TpColors.muted, height: kMyLineHeight)));
    }
    if (!auth.isSignedIn) return _signInPrompt(context, auth);
    final ordersService = context.watch<OrdersService?>();
    if (ordersService == null) {
      return _centered(Text(l10n('servicesUnavailable'),
          textAlign: TextAlign.center,
          style: const TextStyle(
              fontSize: 13, color: TpColors.muted, height: kMyLineHeight)));
    }
    // Role resolves async (users/{uid}.role); admin is known
    // synchronously from the email gate.
    return StreamBuilder<String>(
      stream: auth.roleStream,
      initialData: auth.currentRole,
      builder: (context, roleSnapshot) {
        final role = roleSnapshot.data ?? auth.currentRole;
        final uid = auth.uid ?? '';
        // Factory, not one stream: the History screen needs its
        // own subscription (the merged agent stream is
        // single-subscription), with identical role scoping.
        Stream<List<Order>> streamFactory() {
          if (auth.isAdmin || role == 'admin') {
            return ordersService.watchAllOrders();
          } else if (role == 'agent') {
            return mergeOrderStreams(
              ordersService.watchOrdersForAgent(uid),
              ordersService.watchOrdersForBuyer(uid),
            );
          } else {
            return ordersService.watchOrdersForBuyer(uid);
          }
        }

        return _OrdersListView(
          // Role resolves async and the tab is built at app start
          // (IndexedStack): without this key the list state kept
          // the buyer-only stream captured while role was still
          // 'user', so agents never saw incoming orders (Gary
          // 2026-12-19). Keying by scope recreates the stream
          // when the role/uid resolves or changes.
          key: ValueKey('ordersScope-$uid-$role-${auth.isAdmin}'),
          l10n: l10n,
          myanmar: myanmar,
          onLanguageChanged: onLanguageChanged,
          streamFactory: streamFactory,
          history: false,
        );
      },
    );
  }

  Widget _signInPrompt(BuildContext context, AuthService auth) {
    final l10n = LanguageScope.l10nOf(context, this.l10n);
    return _centered(Column(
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
        Text(l10n('signInToSeeOrders'),
            key: const ValueKey('ordersSignInPrompt'),
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                height: kMyLineHeight)),
        const SizedBox(height: 12),
        GoogleSignInButton(
          key: const ValueKey('ordersSignInButton'),
          label: l10n('signInWithGoogle'),
          onPressed: () async {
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
        ),
      ],
    ));
  }

  Widget _centered(Widget child) {
    return Center(
      child: Padding(padding: const EdgeInsets.all(24), child: child),
    );
  }
}

/// Final/closed statuses: the trade is over, chat is locked.
/// These are shown only in History, never in the main list.
const Set<String> finalOrderStatuses = {
  'completed',
  'cancelled',
  'refunded',
};

bool isFinalOrder(Order order) =>
    finalOrderStatuses.contains(order.status);

/// Open = not final (pending_agent / pending_payment / paid /
/// confirmed /
/// agent_sent / disputed). An unknown status counts as open so
/// it stays visible in the working list instead of vanishing
/// into History.
List<Order> openOrders(List<Order> orders) =>
    orders.where((o) => !isFinalOrder(o)).toList();

/// Closed orders for History, preserving the stream's
/// newest-first order.
List<Order> historyOrders(List<Order> orders) =>
    orders.where(isFinalOrder).toList();

/// Shared list body for the Orders tab (open orders + history
/// icon) and the pushed History screen (closed orders only).
/// Same role-scoped [streamFactory] feeds both; only the
/// status filter differs.
class _OrdersListView extends StatefulWidget {
  final L10n l10n;
  final bool myanmar;
  final ValueChanged<bool> onLanguageChanged;
  final Stream<List<Order>> Function() streamFactory;
  final bool history;
  const _OrdersListView({
    super.key,
    required this.l10n,
    required this.myanmar,
    required this.onLanguageChanged,
    required this.streamFactory,
    required this.history,
  });

  @override
  State<_OrdersListView> createState() => _OrdersListViewState();
}

class _OrdersListViewState extends State<_OrdersListView> {
  late final Stream<List<Order>> _stream = widget.streamFactory();
  // Orders already expiry-checked this session (money 30-min
  // / account 2-hour window, Gary 2026-12-19) so list load does
  // not retry the same cancel on every rebuild.
  final Set<String> _expiryChecked = {};

  void _expireStale(List<Order> orders) {
    OrdersService? service;
    try {
      service = context.read<OrdersService?>();
    } catch (_) {
      service = null;
    }
    if (service == null) return;
    for (final order in orders) {
      if (!OrdersService.isExpirableStatus(order.status) ||
          order.id.isEmpty ||
          _expiryChecked.contains(order.id) ||
          !OrdersService.isOrderWindowExpired(order.createdAt,
              type: order.type)) {
        continue;
      }
      _expiryChecked.add(order.id);
      // Fire and forget: the stream re-emits with the order
      // cancelled (it then leaves the open list for History).
      service.expireOrderIfNeeded(order);
    }
  }

  L10n get l10n => LanguageScope.l10nOf(context, widget.l10n);

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Order>>(
      stream: _stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _centered(Text(l10n('somethingWentWrong'),
              key: ValueKey(
                  widget.history ? 'historyLoadError' : 'ordersLoadError'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 13,
                  color: TpColors.muted,
                  height: kMyLineHeight)));
        }
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final all = snapshot.data ?? const <Order>[];
        if (!widget.history) _expireStale(all);
        final orders =
            widget.history ? historyOrders(all) : openOrders(all);
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                      l10n(widget.history ? 'orderHistory' : 'orders'),
                      style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          height: kMyLineHeight)),
                ),
                if (!widget.history)
                  IconButton(
                    key: const ValueKey('ordersHistoryButton'),
                    tooltip: l10n('history'),
                    icon: const Icon(Icons.history,
                        size: 22, color: TpColors.blue),
                    style: IconButton.styleFrom(
                      backgroundColor: TpColors.blueLight,
                      minimumSize: const Size(40, 40),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => OrderHistoryScreen(
                          l10n: l10n,
                          myanmar: l10n.my,
                          onLanguageChanged: widget.onLanguageChanged,
                          streamFactory: widget.streamFactory,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (orders.isEmpty)
              _centered(Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                      l10n(widget.history
                          ? 'noHistoryOrders'
                          : 'noOpenOrders'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          height: kMyLineHeight)),
                  const SizedBox(height: 4),
                  Text(
                      l10n(widget.history
                          ? 'noHistoryOrdersSub'
                          : 'noOpenOrdersSub'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 12.5,
                          color: TpColors.muted,
                          height: kMyLineHeight)),
                ],
              ))
            else
              ...orders.map((order) => OrderRow(
                    key: ValueKey('orderRow_${order.id}'),
                    l10n: l10n,
                    order: order,
                    detail: order.isAccount
                        ? '${l10n('seller')}: ${order.agentName}'
                        : '${l10n('agent')}: ${order.agentName}',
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
                  )),
          ],
        );
      },
    );
  }

  Widget _centered(Widget child) {
    return Center(
      child: Padding(padding: const EdgeInsets.all(24), child: child),
    );
  }
}

/// History: closed/final orders only, same role scoping as the
/// Orders tab. Tapping a row opens its (locked) escrow chat.
/// Shared TpAppBar gives the consistent blue back arrow.
class OrderHistoryScreen extends StatelessWidget {
  final L10n l10n;
  final bool myanmar;
  final ValueChanged<bool> onLanguageChanged;
  final Stream<List<Order>> Function() streamFactory;
  const OrderHistoryScreen({
    required this.l10n,
    required this.myanmar,
    required this.onLanguageChanged,
    required this.streamFactory,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = LanguageScope.l10nOf(context, this.l10n);
    final myanmar = l10n.my;
    return Scaffold(
      appBar: TpAppBar(
        l10n: l10n,
        myanmar: myanmar,
        onLanguageChanged: onLanguageChanged,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: _OrdersListView(
            l10n: l10n,
            myanmar: myanmar,
            onLanguageChanged: onLanguageChanged,
            streamFactory: streamFactory,
            history: true,
          ),
        ),
      ),
    );
  }
}

/// Merge two order streams (agent + buyer views of the same
/// person) into one list: deduped by order id, newest first.
/// Errors from either stream propagate — never a silent partial
/// list presented as complete.
Stream<List<Order>> mergeOrderStreams(
    Stream<List<Order>> a, Stream<List<Order>> b) {
  late StreamController<List<Order>> controller;
  List<Order>? latestA;
  List<Order>? latestB;
  StreamSubscription<List<Order>>? subA;
  StreamSubscription<List<Order>>? subB;

  void emit() {
    if (latestA == null && latestB == null) return;
    controller.add(mergeOrders(latestA ?? const [], latestB ?? const []));
  }

  controller = StreamController<List<Order>>(
    onListen: () {
      subA = a.listen((orders) {
        latestA = orders;
        emit();
      }, onError: controller.addError);
      subB = b.listen((orders) {
        latestB = orders;
        emit();
      }, onError: controller.addError);
    },
    onCancel: () async {
      await subA?.cancel();
      await subB?.cancel();
    },
  );
  return controller.stream;
}

/// Dedupe by id (first occurrence wins; id-less orders are kept
/// as-is) and sort newest first by createdAt (missing timestamps
/// — a just-created order whose server timestamp has not landed
/// — sort last rather than crashing).
List<Order> mergeOrders(List<Order> a, List<Order> b) {
  final seen = <String>{};
  final merged = <Order>[];
  for (final order in [...a, ...b]) {
    if (order.id.isNotEmpty && !seen.add(order.id)) continue;
    merged.add(order);
  }
  merged.sort((x, y) {
    final xTime = x.createdAt;
    final yTime = y.createdAt;
    if (xTime == null && yTime == null) return 0;
    if (xTime == null) return 1;
    if (yTime == null) return -1;
    return yTime.compareTo(xTime);
  });
  return merged;
}

/// One tappable order row, shared by the Orders tab, the Agent
/// Dashboard incoming orders and the Admin Panel all-orders list
/// so all three look and behave the same. [detail] is the
/// caller-specific second line (agent name, buyer id, ...).
class OrderRow extends StatelessWidget {
  final L10n l10n;
  final Order order;
  final String detail;
  final VoidCallback onTap;
  const OrderRow({
    required this.l10n,
    required this.order,
    required this.detail,
    required this.onTap,
    super.key,
  });

  /// Red unread-message badge for this order (Gary
  /// 2026-12-19), live from UnreadBadges; hidden at 0 and
  /// when the provider is absent (isolated tests).
  Widget _unreadBadge(BuildContext context) {
    UnreadBadges? unread;
    try {
      unread = context.read<UnreadBadges?>();
    } catch (_) {
      unread = null;
    }
    if (unread == null || order.id.isEmpty) {
      return const SizedBox.shrink();
    }
    return ValueListenableBuilder<Map<String, int>>(
      valueListenable: unread.counts,
      builder: (_, counts, __) {
        final count = counts[order.id] ?? 0;
        if (count == 0) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(left: 6),
          child: TpCountBadge(
            key: ValueKey('orderUnreadBadge_${order.id}'),
            count: count,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = LanguageScope.l10nOf(context, this.l10n);
    final isBuy = order.direction == 'buy';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      color: TpColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: TpColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (order.isAccount)
                    Container(
                      width: 28,
                      height: 28,
                      decoration: const BoxDecoration(
                          color: TpColors.blueLight,
                          shape: BoxShape.circle),
                      child: Icon(
                          order.category == 'monetized'
                              ? Icons.monetization_on
                              : Icons.sports_esports,
                          size: 16,
                          color: TpColors.blue),
                    )
                  else
                    CurrencyChip(order.currency),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      order.isAccount
                          ? order.title
                          : '${isBuy ? l10n('buy') : l10n('sell')} '
                              '${formatForeign(order.amount)} ${order.currency}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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
                      l10n.orderStatus(order.status),
                      style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: TpColors.blue,
                          height: kMyLineHeight),
                    ),
                  ),
                  _unreadBadge(context),
                  const Icon(Icons.chevron_right,
                      size: 18, color: TpColors.muted),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                detail,
                style: const TextStyle(
                    fontSize: 12,
                    color: TpColors.muted,
                    height: kMyLineHeight),
              ),
              const SizedBox(height: 2),
              Text(
                '${l10n('total')}: ${formatMmk(order.totalMmk)} MMK · '
                '${l10n('fee')}: ${formatMmk(order.feeMmk)} MMK',
                style: const TextStyle(
                    fontSize: 12,
                    color: TpColors.muted,
                    height: kMyLineHeight),
              ),
              if (OrdersService.isExpirableStatus(order.status) ||
                  order.status == 'paid' ||
                  order.status == 'confirmed' ||
                  order.status == 'agent_sent' ||
                  order.status == 'disputed')
                _OrderCountdownRow(order: order, l10n: l10n),
            ],
          ),
        ),
      ),
    );
  }
}

/// Live countdown on the order card (Gary 2026-12-19: money
/// 30 min, account 2 hours; paid/disputed show the
/// no-auto-cancel note instead). One 1-second timer per
/// expirable card; disposed with it.
class _OrderCountdownRow extends StatefulWidget {
  final Order order;
  final L10n l10n;
  const _OrderCountdownRow({required this.order, required this.l10n});

  @override
  State<_OrderCountdownRow> createState() =>
      _OrderCountdownRowState();
}

class _OrderCountdownRowState extends State<_OrderCountdownRow> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = LanguageScope.l10nOf(context, widget.l10n);
    final order = widget.order;
    if (!OrdersService.isExpirableStatus(order.status)) {
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          key: ValueKey('orderNoAutoCancel_${order.id}'),
          children: [
            const Icon(Icons.shield_outlined,
                size: 14, color: TpColors.green),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                l10n('orderNoAutoCancel'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: TpColors.green,
                    height: kMyLineHeight),
              ),
            ),
          ],
        ),
      );
    }
    final left = OrdersService.orderRemaining(order.createdAt,
            type: order.type) ??
        OrdersService.orderWindowForType(order.type);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        key: ValueKey('orderCountdown_${widget.order.id}'),
        children: [
          const Icon(Icons.timer_outlined,
              size: 14, color: TpColors.red),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              '${l10n('orderExpiresIn')} '
              '${OrdersService.formatCountdown(left)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: TpColors.red,
                  height: kMyLineHeight),
            ),
          ),
        ],
      ),
    );
  }
}
