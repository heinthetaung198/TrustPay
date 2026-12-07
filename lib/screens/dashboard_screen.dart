import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n.dart';
import '../services/auth_service.dart';
import '../widgets.dart';
import 'admin_panel_screen.dart';
import 'agent_application_screen.dart';
import 'agent_apply_intro_screen.dart';
import 'agent_dashboard_screen.dart';

/// Agent actions, reached from the Profile menu (the Agent tab
/// is gone — 2026-12-07, Profile is the single home for agent
/// actions). Routes by role:
///
/// - signed out -> sign-in prompt
/// - role 'user' -> agent application intro (explains what an
///   agent is; the form opens only on "Apply to be an agent")
/// - role 'agent-pending' -> "application pending" state
/// - role 'agent' -> Agent Dashboard
/// - role 'admin' -> Admin Panel (with a link to the Agent
///   Dashboard too, since Gary may act as an agent)
///
/// Firebase calls can fail (e.g. Firebase unavailable), so
/// every failure shows a friendly error state instead of crashing.
class DashboardScreen extends StatelessWidget {
  final L10n l10n;

  /// Back action for the agent intro. When this screen is pushed
  /// from Profile, no callback is passed and Back pops the route.
  final VoidCallback? onBack;

  const DashboardScreen({required this.l10n, this.onBack, super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService?>();
    if (auth == null) {
      return _errorState(l10n('servicesUnavailable'));
    }
    if (!auth.isSignedIn) return _signInPrompt(context, auth);
    return StreamBuilder<String>(
      stream: auth.roleStream,
      initialData: auth.currentRole,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _errorState(l10n('somethingWentWrong'));
        }
        final role = snapshot.data ?? auth.currentRole;
        return switch (role) {
          'agent' => AgentDashboardScreen(l10n: l10n),
          'agent-pending' => _pendingState(context, auth),
          'admin' => _adminView(context),
          _ => AgentApplyIntro(
              l10n: l10n,
              onBack: onBack ?? () => Navigator.of(context).pop(),
              onApply: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => AgentApplicationScreen(l10n: l10n),
                ),
              ),
            ),
        };
      },
    );
  }

  /// Admin sees the panel, plus a button to open the Agent
  /// Dashboard (Gary may also trade as an agent).
  Widget _adminView(BuildContext context) {
    return Column(
      children: [
        Expanded(child: AdminPanelScreen(l10n: l10n)),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: SizedBox(
            width: double.infinity,
            height: 44,
            child: OutlinedButton.icon(
              key: const ValueKey('viewAgentDashboardButton'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => AgentDashboardScreen(
                      l10n: l10n, showAppBar: true),
                ),
              ),
              icon: const Icon(Icons.storefront_outlined, size: 18),
              label: Text(l10n('viewAgentDashboard'),
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      height: kMyLineHeight)),
            ),
          ),
        ),
      ],
    );
  }

  /// Pending state: the application is under review. There is no
  /// watch-my-application API in the data layer, so the submitted
  /// details cannot be shown here — only the state + note.
  Widget _pendingState(BuildContext context, AuthService auth) {
    final name = auth.currentUser?.displayName ??
        auth.currentUser?.email ??
        '';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: TpColors.goldLight,
                borderRadius: BorderRadius.circular(32),
              ),
              child: const Icon(Icons.hourglass_top,
                  size: 32, color: TpColors.gold),
            ),
            const SizedBox(height: 12),
            Text(
              l10n('applicationPending'),
              key: const ValueKey('applicationPendingState'),
              style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  height: kMyLineHeight),
            ),
            const SizedBox(height: 4),
            if (name.isNotEmpty)
              Text(name,
                  style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      height: kMyLineHeight)),
            const SizedBox(height: 4),
            Text(
              l10n('applicationUnderReview'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 13,
                  color: TpColors.muted,
                  height: kMyLineHeight),
            ),
          ],
        ),
      ),
    );
  }

  Widget _signInPrompt(BuildContext context, AuthService auth) {
    return Center(
      child: Padding(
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
              child: const Icon(Icons.badge_outlined,
                  size: 32, color: TpColors.blue),
            ),
            const SizedBox(height: 12),
            Text(
              l10n('roleAgent'),
              style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  height: kMyLineHeight),
            ),
            const SizedBox(height: 4),
            Text(
              l10n('signInToContinue'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 13,
                  color: TpColors.muted,
                  height: kMyLineHeight),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: GoogleSignInButton(
                key: const ValueKey('dashboardSignInButton'),
                label: l10n('signInWithGoogle'),
                onPressed: () async {
                  try {
                    await auth.signInWithGoogle();
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                            content:
                                Text(l10n('somethingWentWrong'))),
                      );
                    }
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _errorState(String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline,
                size: 32, color: TpColors.red),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 13,
                  color: TpColors.muted,
                  height: kMyLineHeight),
            ),
          ],
        ),
      ),
    );
  }
}
