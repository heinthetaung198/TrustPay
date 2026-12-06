import 'package:flutter/material.dart';

import '../l10n.dart';
import '../widgets.dart';

/// Profile tab: account header, menu, and order history.
/// No orders exist yet — the history shows an empty state, and there
/// are no fake trade stats until real trades happen.
class ProfileScreen extends StatelessWidget {
  final L10n l10n;
  const ProfileScreen({required this.l10n, super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        _header(l10n),
        SectionTitle(l10n('profile')),
        _menu(l10n),
        SectionTitle(l10n('orderHistory')),
        _emptyOrders(l10n),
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
                    style: const TextStyle(
                        fontSize: 12,
                        color: TpColors.muted,
                        height: kMyLineHeight)),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: TpColors.muted),
        ],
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
            title: Text(item.$2,
                style: const TextStyle(
                    fontSize: 13.5, height: kMyLineHeight)),
            trailing:
                const Icon(Icons.chevron_right, size: 18, color: TpColors.muted),
            onTap: () {},
          );
        }).toList(),
      ),
    );
  }

  Widget _emptyOrders(L10n l10n) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      elevation: 0,
      color: TpColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: TpColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
        child: Column(
          children: [
            const Icon(Icons.receipt_long_outlined,
                size: 32, color: TpColors.muted),
            const SizedBox(height: 8),
            Text(
              l10n('noOrders'),
              style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  height: kMyLineHeight),
            ),
            const SizedBox(height: 4),
            Text(
              l10n('noOrdersSub'),
              style: const TextStyle(
                  fontSize: 12.5,
                  color: TpColors.muted,
                  height: kMyLineHeight),
            ),
          ],
        ),
      ),
    );
  }
}
