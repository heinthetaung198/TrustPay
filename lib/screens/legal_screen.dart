import 'package:flutter/material.dart';

import '../l10n.dart';
import '../language_scope.dart';
import '../tp_app_bar.dart';
import '../widgets.dart';

/// Privacy Policy and Terms of Use — plain-language legal
/// screens, English/Myanmar via l10n (pv*/tm* keys), linked
/// from the Profile menu and under the Profile sign-in button
/// so they are readable before signing in.
///
/// Content accuracy rules (keep in sync with the real model):
/// Admin Gary is the escrow holder, fee is 1%, payment is
/// manual KPay with the number sent by Admin in the order
/// chat (no KPay number is ever printed here), money orders
/// expire in 30 min / account orders in 2 hours before
/// payment, disputes are after payment with Admin deciding,
/// and data-deletion requests go to Admin Gary in an order
/// chat. Data collected: Google profile, agent application,
/// listings, orders, chat, FCM token + device info, optional
/// Telegram link, reports/pings (see pvCollectBody).

class PrivacyScreen extends StatelessWidget {
  final L10n l10n;
  final bool myanmar;
  final ValueChanged<bool> onLanguageChanged;

  const PrivacyScreen({
    required this.l10n,
    required this.myanmar,
    required this.onLanguageChanged,
    super.key,
  });

  @override
  Widget build(BuildContext context) => _LegalScreen(
    l10n: l10n,
    myanmar: myanmar,
    onLanguageChanged: onLanguageChanged,
    icon: Icons.privacy_tip_outlined,
    titleKey: 'privacyPolicy',
    updatedKey: 'privacyUpdated',
    sections: const [
      ('pvWhatTitle', 'pvWhatBody', Icons.shield_outlined),
      ('pvCollectTitle', 'pvCollectBody', Icons.folder_outlined),
      ('pvUseTitle', 'pvUseBody', Icons.visibility_outlined),
      ('pvRetentionTitle', 'pvRetentionBody', Icons.schedule),
      ('pvDeleteTitle', 'pvDeleteBody', Icons.delete_outline),
      ('pvContactTitle', 'pvContactBody', Icons.help_outline),
    ],
  );
}

class TermsScreen extends StatelessWidget {
  final L10n l10n;
  final bool myanmar;
  final ValueChanged<bool> onLanguageChanged;

  const TermsScreen({
    required this.l10n,
    required this.myanmar,
    required this.onLanguageChanged,
    super.key,
  });

  @override
  Widget build(BuildContext context) => _LegalScreen(
    l10n: l10n,
    myanmar: myanmar,
    onLanguageChanged: onLanguageChanged,
    icon: Icons.description_outlined,
    titleKey: 'termsOfUse',
    updatedKey: 'legalUpdated',
    sections: const [
      ('tmEscrowTitle', 'tmEscrowBody', Icons.shield_outlined),
      ('tmFeeTitle', 'tmFeeBody', Icons.percent),
      ('tmExpiryTitle', 'tmExpiryBody', Icons.schedule),
      ('tmDisputeTitle', 'tmDisputeBody', Icons.gavel_outlined),
      ('tmAccountTitle', 'tmAccountBody', Icons.sports_esports_outlined),
      ('tmRulesTitle', 'tmRulesBody', Icons.warning_amber_outlined),
      ('tmContactTitle', 'tmContactBody', Icons.help_outline),
    ],
  );
}

class _LegalScreen extends StatelessWidget {
  final L10n l10n;
  final bool myanmar;
  final ValueChanged<bool> onLanguageChanged;
  final IconData icon;
  final String titleKey;
  final String updatedKey;

  /// (title l10n key, body l10n key, icon) per section.
  final List<(String, String, IconData)> sections;

  const _LegalScreen({
    required this.l10n,
    required this.myanmar,
    required this.onLanguageChanged,
    required this.icon,
    required this.titleKey,
    required this.updatedKey,
    required this.sections,
  });

  @override
  Widget build(BuildContext context) {
    // Live language, like HelpScreen: toggling in the AppBar
    // re-renders this screen in place.
    final l10n = LanguageScope.l10nOf(context, this.l10n);
    return Scaffold(
      appBar: TpAppBar(
        l10n: l10n,
        myanmar: l10n.my,
        onLanguageChanged: onLanguageChanged,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            children: [
              TpScreenHeader(icon: icon, title: l10n(titleKey)),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Text(
                  l10n(updatedKey),
                  style: const TextStyle(
                    fontSize: 12,
                    color: TpColors.muted,
                    height: kMyLineHeight,
                  ),
                ),
              ),
              for (final (titleKey, bodyKey, sectionIcon) in sections)
                InfoCard(
                  title: l10n(titleKey),
                  body: l10n(bodyKey),
                  icon: sectionIcon,
                ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
