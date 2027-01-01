import 'package:flutter/material.dart';

import '../l10n.dart';
import '../logo_asset.dart';
import '../language_scope.dart';
import '../services/auth_service.dart';
import '../tp_app_bar.dart';
import '../widgets.dart';

/// Onboarding choice (Gary 2026-12-30): after Google sign-in
/// (not via Agent apply) the user must pick one — Merchant
/// (goes to the agent apply intro) or User (goes Home).
/// The choice is stored on users/{uid}.intent; Home then shows
/// the Ads card again instead of the merchant hero. No back:
/// one must be chosen. Pops with 'merchant' or 'user'.
class OnboardingChoiceScreen extends StatefulWidget {
  final L10n l10n;
  final bool myanmar;
  final ValueChanged<bool> onLanguageChanged;
  final AuthService auth;
  const OnboardingChoiceScreen({
    required this.l10n,
    required this.myanmar,
    required this.onLanguageChanged,
    required this.auth,
    super.key,
  });

  @override
  State<OnboardingChoiceScreen> createState() => _OnboardingChoiceScreenState();
}

class _OnboardingChoiceScreenState extends State<OnboardingChoiceScreen> {
  bool _saving = false;

  Future<void> _choose(String intent) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.auth.saveIntent(intent);
      if (mounted) Navigator.of(context).pop(intent);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      final l10n = LanguageScope.l10nOf(context, widget.l10n);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n('somethingWentWrong'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = LanguageScope.l10nOf(context, widget.l10n);
    return PopScope(
      canPop: false,
      child: Scaffold(
        appBar: TpAppBar(
          l10n: l10n,
          myanmar: l10n.my,
          onLanguageChanged: widget.onLanguageChanged,
          showBack: false,
          showBell: false,
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Center(child: TpLogo(size: 64)),
                    const SizedBox(height: 16),
                    Text(
                      l10n('onboardingQuestion'),
                      key: const ValueKey('onboardingQuestion'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        height: kMyLineHeight,
                      ),
                    ),
                    const SizedBox(height: 24),
                    _choiceCard(
                      key: const ValueKey('onboardingMerchantButton'),
                      icon: Icons.storefront_outlined,
                      title: l10n('onboardingMerchant'),
                      sub: l10n('onboardingMerchantSub'),
                      primary: true,
                      onTap: () => _choose('merchant'),
                    ),
                    const SizedBox(height: 12),
                    _choiceCard(
                      key: const ValueKey('onboardingUserButton'),
                      icon: Icons.swap_horiz,
                      title: l10n('onboardingUser'),
                      sub: l10n('onboardingUserSub'),
                      primary: false,
                      onTap: () => _choose('user'),
                    ),
                    if (_saving) ...[
                      const SizedBox(height: 20),
                      const Center(child: CircularProgressIndicator()),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _choiceCard({
    required Key key,
    required IconData icon,
    required String title,
    required String sub,
    required bool primary,
    required VoidCallback onTap,
  }) {
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: primary ? TpColors.blue : TpColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: primary ? TpColors.blue : TpColors.border),
      ),
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(16),
        onTap: _saving ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Icon(
                icon,
                size: 30,
                color: primary ? Colors.white : TpColors.blue,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: primary ? Colors.white : TpColors.text,
                        height: kMyLineHeight,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      sub,
                      style: TextStyle(
                        fontSize: 13,
                        color: primary ? Colors.white : TpColors.muted,
                        height: kMyLineHeight,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                color: primary ? Colors.white : TpColors.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
