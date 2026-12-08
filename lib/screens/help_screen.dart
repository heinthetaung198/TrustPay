import 'package:flutter/material.dart';

import '../l10n.dart';
import '../widgets.dart';

/// Help & Support: plain-language FAQ about how TrustPay works.
///
/// No KPay number is shown anywhere — Admin Gary sends the KPay
/// number in the order chat, and the text says so.
class HelpScreen extends StatelessWidget {
  final L10n l10n;

  const HelpScreen({required this.l10n, super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(l10n('help'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            children: [
              const SizedBox(height: 6),
              InfoCard(
                title: l10n('howEscrowWorks'),
                body: l10n('howEscrowWorksBody'),
                icon: Icons.shield_outlined,
              ),
              InfoCard(
                title: l10n('howToBuy'),
                body: l10n('howToBuyBody'),
                icon: Icons.shopping_bag_outlined,
              ),
              InfoCard(
                title: l10n('howToSell'),
                body: l10n('howToSellBody'),
                icon: Icons.sell_outlined,
              ),
              InfoCard(
                title: l10n('escrowFeeTitle'),
                body: l10n('escrowFeeBody'),
                icon: Icons.percent,
              ),
              InfoCard(
                title: l10n('paymentsManualTitle'),
                body: l10n('paymentsManualBody'),
                icon: Icons.account_balance_wallet_outlined,
              ),
              InfoCard(
                title: l10n('needMoreHelp'),
                body: l10n('needMoreHelpBody'),
                icon: Icons.help_outline,
                highlight: TpColors.blueLight,
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
