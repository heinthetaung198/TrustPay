import 'package:flutter/material.dart';

import '../l10n.dart';
import '../widgets.dart';

/// Wallet: honest about what TrustPay does NOT have — there is no
/// in-app balance, no transaction list, and no automatic payment.
/// Every payment is manual with KPay to Admin Gary, the escrow
/// holder. No balance, fake transactions, or KPay number is
/// invented here.
class WalletScreen extends StatelessWidget {
  final L10n l10n;

  const WalletScreen({required this.l10n, super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(l10n('wallet'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            children: [
              const SizedBox(height: 6),
              InfoCard(
                title: l10n('walletNoBalance'),
                body: l10n('walletNoBalanceBody'),
                icon: Icons.account_balance_wallet_outlined,
              ),
              InfoCard(
                title: l10n('walletFeeTitle'),
                body: l10n('walletFeeBody'),
                icon: Icons.percent,
              ),
              InfoCard(
                title: l10n('walletHowToPay'),
                body: l10n('walletHowToPayBody'),
                icon: Icons.payments_outlined,
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
