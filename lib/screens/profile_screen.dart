import 'package:flutter/material.dart';

import '../data.dart';
import '../l10n.dart';
import '../widgets.dart';

/// Profile tab: stats, menu, order history with tabs + status badges.
class ProfileScreen extends StatefulWidget {
  final L10n l10n;
  const ProfileScreen({required this.l10n, super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  String _tab = 'all';

  @override
  Widget build(BuildContext context) {
    final l10n = widget.l10n;
    final orders = demoOrders.where((o) {
      if (_tab == 'all') return true;
      if (_tab == 'active') return o.status == 'active';
      return o.status == 'completed';
    }).toList();

    return ListView(
      children: [
        _header(l10n),
        _stats(l10n),
        SectionTitle(l10n('profile')),
        _menu(l10n),
        SectionTitle(l10n('orderHistory')),
        _historyTabs(l10n),
        ...orders.map((o) => _orderCard(o, l10n)),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _header(L10n l10n) {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Row(
        children: [
          const CircleAvatar(
            radius: 26,
            backgroundColor: TpColors.blueLight,
            child: Icon(Icons.person, size: 30, color: TpColors.blue),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('Gary',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700)),
                    const SizedBox(width: 6),
                    VerifiedBadge(l10n),
                  ],
                ),
                const SizedBox(height: 2),
                Text(l10n('memberSince'),
                    style: const TextStyle(fontSize: 12, color: TpColors.muted)),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: TpColors.muted),
        ],
      ),
    );
  }

  Widget _stats(L10n l10n) {
    final stats = [
      ('128', l10n('trades')),
      ('4.9', l10n('rating')),
      ('98%', l10n('completed')),
    ];
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Row(
        children: stats.map((s) {
          return Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                color: TpColors.bg,
                borderRadius: BorderRadius.circular(10),
              ),
              margin: const EdgeInsets.only(right: 8),
              child: Column(
                children: [
                  Text(s.$1,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w800)),
                  Text(s.$2,
                      style: const TextStyle(
                          fontSize: 11, color: TpColors.muted)),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _menu(L10n l10n) {
    final items = [
      (Icons.receipt_long, l10n('myOrders')),
      (Icons.rocket_launch, l10n('boostListing')),
      (Icons.account_balance_wallet, l10n('wallet')),
      (Icons.settings, l10n('settings')),
      (Icons.help_outline, l10n('help')),
    ];
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      elevation: 0,
      color: TpColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: TpColors.border),
      ),
      child: Column(
        children: items.map((item) {
          return ListTile(
            dense: true,
            leading: Icon(item.$1, size: 20, color: TpColors.blue),
            title: Text(item.$2, style: const TextStyle(fontSize: 13.5)),
            trailing:
                const Icon(Icons.chevron_right, size: 18, color: TpColors.muted),
            onTap: () {},
          );
        }).toList(),
      ),
    );
  }

  Widget _historyTabs(L10n l10n) {
    final tabs = [
      ('all', l10n('all')),
      ('active', l10n('active')),
      ('completed', l10n('done')),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: tabs.map((t) {
          final selected = _tab == t.$1;
          return Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ChoiceChip(
              label: Text(t.$2, style: const TextStyle(fontSize: 12)),
              selected: selected,
              onSelected: (_) => setState(() => _tab = t.$1),
              selectedColor: TpColors.blue,
              labelStyle:
                  TextStyle(color: selected ? Colors.white : TpColors.text),
              backgroundColor: Colors.white,
              side: const BorderSide(color: TpColors.border),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _orderCard(OrderItem order, L10n l10n) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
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
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(order.title,
                      style: const TextStyle(
                          fontSize: 13.5, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text('${order.id} • ${order.date}',
                      style: const TextStyle(
                          fontSize: 11, color: TpColors.muted)),
                  const SizedBox(height: 4),
                  Text(order.amount,
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: TpColors.blueDark)),
                ],
              ),
            ),
            StatusBadge(status: order.status, l10n: l10n),
          ],
        ),
      ),
    );
  }
}
