import 'package:flutter/material.dart';

import '../l10n.dart';
import '../widgets.dart';
import 'agent_application_screen.dart';

/// Intro shown BEFORE the agent application form: explains what an
/// agent is and that regular users do NOT need to apply to buy or
/// sell. The old flow showed the bare form the moment a signed-in
/// user opened the Dashboard tab, with no explanation — confusing
/// for users who only want to trade. The form itself is unchanged;
/// this screen just gates it behind one tap on "Apply to be an agent".
class AgentApplyIntro extends StatelessWidget {
  final L10n l10n;
  final VoidCallback onApply;

  /// Explicit back action: the tab body returns to the Home tab,
  /// the pushed intro screen pops its route. The intro sits on a
  /// tab root (or under an AppBar whose back arrow is easy to
  /// miss), so users get a visible "← Back" control either way.
  final VoidCallback onBack;

  const AgentApplyIntro(
      {required this.l10n,
      required this.onApply,
      required this.onBack,
      super.key});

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
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('agentIntroBackButton'),
                  onPressed: onBack,
                  icon: const Icon(Icons.arrow_back, size: 18),
                  label: Text(l10n('back'),
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          height: kMyLineHeight)),
                  style: TextButton.styleFrom(
                    foregroundColor: TpColors.blue,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 4),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ),
              const SizedBox(height: 8),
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
/// same content under an AppBar; Apply pushes the form on top.
class AgentApplyIntroScreen extends StatelessWidget {
  final L10n l10n;

  const AgentApplyIntroScreen({required this.l10n, super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(l10n('applyToBeAgent'))),
      body: AgentApplyIntro(
        l10n: l10n,
        onBack: () => Navigator.of(context).pop(),
        onApply: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => AgentApplicationScreen(l10n: l10n),
          ),
        ),
      ),
    );
  }
}
