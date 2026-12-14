import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data.dart';
import '../l10n.dart';
import '../services/auth_service.dart';
import '../services/orders_service.dart';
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
        final Stream<List<Order>> stream;
        if (auth.isAdmin || role == 'admin') {
          stream = ordersService.watchAllOrders();
        } else if (role == 'agent') {
          stream = mergeOrderStreams(
            ordersService.watchOrdersForAgent(uid),
            ordersService.watchOrdersForBuyer(uid),
          );
        } else {
          stream = ordersService.watchOrdersForBuyer(uid);
        }
        return _orderList(stream);
      },
    );
  }

  Widget _orderList(Stream<List<Order>> stream) {
    return StreamBuilder<List<Order>>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _centered(Text(l10n('somethingWentWrong'),
              key: const ValueKey('ordersLoadError'),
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
        final orders = snapshot.data ?? const <Order>[];
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Text(l10n('orders'),
                style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    height: kMyLineHeight)),
            const SizedBox(height: 12),
            if (orders.isEmpty)
              _centered(Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(l10n('noOrders'),
                      style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          height: kMyLineHeight)),
                  const SizedBox(height: 4),
                  Text(l10n('noOrdersSub'),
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
                    detail: '${l10n('agent')}: ${order.agentName}',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => PushedEscrowScreen(
                          l10n: l10n,
                          order: order,
                          orderId: order.id.isEmpty ? null : order.id,
                          myanmar: myanmar,
                          onLanguageChanged: onLanguageChanged,
                        ),
                      ),
                    ),
                  )),
          ],
        );
      },
    );
  }

  Widget _signInPrompt(BuildContext context, AuthService auth) {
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

  @override
  Widget build(BuildContext context) {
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
                      l10n.orderStatus(order.status),
                      style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: TpColors.blue,
                          height: kMyLineHeight),
                    ),
                  ),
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
            ],
          ),
        ),
      ),
    );
  }
}
