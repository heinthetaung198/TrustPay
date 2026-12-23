import 'package:flutter/material.dart';

import '../l10n.dart';
import '../language_scope.dart';
import '../tp_app_bar.dart';
import '../widgets.dart';
import 'support_screen.dart';

/// Help & Support: plain-language FAQ about how TrustPay works.
///
/// No KPay number is shown anywhere — Admin sends the KPay
/// number in the order chat, and the text says so.
class HelpScreen extends StatelessWidget {
  final L10n l10n;

  /// Current language (true = Myanmar) — the shared AppBar's
  /// toggle needs it, and the toggle calls this back.
  final bool myanmar;
  final ValueChanged<bool> onLanguageChanged;

  const HelpScreen({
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
                  icon: Icons.help_outline, title: l10n('help')),
              // FAQ/help content first; the Support button + form
              // sits lower, below the help items (Gary 2026-12-24:
              // it was too high at the top).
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
              const SizedBox(height: 6),
              // Support form lives here (Profile → Help &
              // Support), not as a bottom tab — Gary 2026-12-21.
              // Own-messages list stays under the form.
              SupportFormSection(l10n: l10n),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
