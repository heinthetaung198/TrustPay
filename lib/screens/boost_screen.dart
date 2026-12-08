import 'package:flutter/material.dart';

import '../l10n.dart';
import '../widgets.dart';

/// Boost: what paid merchant promotion is, and how to get it.
///
/// Deliberately no price: Boost pricing is set by Admin Gary and
/// there is no fixed price in the app. The screen says so and
/// points the merchant at Admin Gary (via any order chat) instead
/// of inventing a number.
class BoostScreen extends StatelessWidget {
  final L10n l10n;

  const BoostScreen({required this.l10n, super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(l10n('boostListing'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            children: [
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
