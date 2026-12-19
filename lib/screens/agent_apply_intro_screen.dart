import 'package:flutter/material.dart';

import '../l10n.dart';
import '../language_scope.dart';
import '../tp_app_bar.dart';
import '../widgets.dart';
import 'agent_application_screen.dart';

/// Intro shown BEFORE the agent application form: explains what an
/// agent is and that regular users do NOT need to apply to buy or
/// sell. The old flow showed the bare form the moment a signed-in
/// user opened the Dashboard tab, with no explanation — confusing
/// for users who only want to trade. The form itself is unchanged;
/// this screen just gates it behind one tap on "Apply to be an agent".
///
/// Back is the AppBar's blue back arrow (every pushed screen has
/// one now) — the intro's old in-content "← Back" button is gone,
/// so back is the same everywhere in the app.
class AgentApplyIntro extends StatelessWidget {
  final L10n l10n;
  final VoidCallback onApply;

  const AgentApplyIntro(
      {required this.l10n, required this.onApply, super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: TpColors.blueLight,
                  borderRadius: BorderRadius.circular(32),
                ),
                child: const Icon(Icons.storefront_outlined,
                    size: 32, color: TpColors.blue),
              ),
              const SizedBox(height: 12),
              Text(
                l10n('becomeAgent'),
                key: const ValueKey('agentApplyIntro'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    height: kMyLineHeight),
              ),
              const SizedBox(height: 8),
              Text(
                l10n('agentIntroBody'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 13,
                    color: TpColors.text,
                    height: kMyLineHeight),
              ),
              const SizedBox(height: 8),
              Text(
                l10n('agentIntroNoNeed'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 13,
                    color: TpColors.muted,
                    height: kMyLineHeight),
              ),
              const SizedBox(height: 20),
              // Compact outlined action, centred at 220px — not a
              // full-width solid-blue slab (Gary's feedback).
              SizedBox(
                width: 220,
                height: 44,
                child: OutlinedButton(
                  key: const ValueKey('introApplyButton'),
                  onPressed: onApply,
                  style: OutlinedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: TpColors.blue,
                    side: const BorderSide(color: TpColors.blue),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: Text(l10n('applyToBeAgent'),
                      style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          height: kMyLineHeight)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pushed-route version of the intro (Profile / Marketplace entries):
/// same content under the shared TpAppBar; Apply pushes the form on top.
class AgentApplyIntroScreen extends StatelessWidget {
  final L10n l10n;

  /// Current language (true = Myanmar) — the shared AppBar's
  /// toggle needs it, and the toggle calls this back.
  final bool myanmar;
  final ValueChanged<bool> onLanguageChanged;

  const AgentApplyIntroScreen({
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
      // the bar disappear when this screen opened.
      appBar: TpAppBar(
        l10n: l10n,
        myanmar: myanmar,
        onLanguageChanged: onLanguageChanged,
      ),
      body: AgentApplyIntro(
        l10n: l10n,
        onApply: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => AgentApplicationScreen(
                l10n: l10n,
                myanmar: myanmar,
                onLanguageChanged: onLanguageChanged),
          ),
        ),
      ),
    );
  }
}
