import 'package:flutter/material.dart';

import '../l10n.dart';
import '../language_scope.dart';
import '../tp_app_bar.dart';
import '../widgets.dart';

/// Boost: what paid merchant promotion is, and how to get it.
///
/// Deliberately no price: Boost pricing is set by Admin Gary and
/// there is no fixed price in the app. The screen says so and
/// points the merchant at Admin Gary (via any order chat) instead
/// of inventing a number.
class BoostScreen extends StatelessWidget {
  final L10n l10n;

  /// Current language (true = Myanmar) — the shared AppBar's
  /// toggle needs it, and the toggle calls this back.
  final bool myanmar;
  final ValueChanged<bool> onLanguageChanged;

  const BoostScreen({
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
                icon: Icons.rocket_launch,
                title: l10n('boostListing'),
                iconBackground: TpColors.goldLight,
                iconColor: TpColors.gold,
              ),
              const SizedBox(height: 6),
              InfoCard(
                title: l10n('whatIsBoost'),
                body: l10n('whatIsBoostBody'),
                icon: Icons.rocket_launch,
              ),
              InfoCard(
                title: l10n('boostPriceTitle'),
                body: l10n('boostPriceBody'),
                icon: Icons.payments_outlined,
              ),
              InfoCard(
                title: l10n('boostNextStep'),
                body: l10n('boostNextStepBody'),
                icon: Icons.chat_outlined,
                highlight: TpColors.goldLight,
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
