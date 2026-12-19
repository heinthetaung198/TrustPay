import 'package:flutter/material.dart';

import '../l10n.dart';
import '../language_scope.dart';
import '../tp_app_bar.dart';
import '../widgets.dart';

/// Wallet: honest about what TrustPay does NOT have — there is no
/// in-app balance, no transaction list, and no automatic payment.
/// Every payment is manual with KPay to Admin Gary, the escrow
/// holder. No balance, fake transactions, or KPay number is
/// invented here.
class WalletScreen extends StatelessWidget {
  final L10n l10n;

  /// Current language (true = Myanmar) — the shared AppBar's
  /// toggle needs it, and the toggle calls this back.
  final bool myanmar;
  final ValueChanged<bool> onLanguageChanged;

  const WalletScreen({
    required this.l10n,
    required this.myanmar,
    required this.onLanguageChanged,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = LanguageScope.l10nOf(context, this.l10n);
    final myanmar = l10n.my;
    return Scaffold(
      // The shared top bar stays visible (TrustPay + language +
      // bell, blue back arrow) — the old title-only AppBar made
      // the bar disappear when this screen opened. The screen's
      // own title is the header below.
      appBar: TpAppBar(
        l10n: l10n,
        myanmar: myanmar,
        onLanguageChanged: onLanguageChanged,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            children: [
              TpScreenHeader(
                  icon: Icons.account_balance_wallet_outlined,
                  title: l10n('wallet')),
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
