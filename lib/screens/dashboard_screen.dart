import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n.dart';
import '../services/auth_service.dart';
import '../widgets.dart';
import 'admin_panel_screen.dart';
import 'agent_application_screen.dart';
import 'agent_dashboard_screen.dart';

/// Dashboard tab (5th bottom-nav tab): routes by role.
///
/// - signed out -> sign-in prompt
/// - role 'user' -> agent application form
/// - role 'agent-pending' -> "application pending" state
/// - role 'agent' -> Agent Dashboard
/// - role 'admin' -> Admin Panel (with a link to the Agent
///   Dashboard too, since Gary may act as an agent)
///
/// Firebase calls can fail (e.g. Firebase unavailable), so
/// every failure shows a friendly error state instead of crashing.
class DashboardScreen extends StatelessWidget {
  final L10n l10n;
  const DashboardScreen({required this.l10n, super.key});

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
          _ => AgentApplicationScreen(l10n: l10n),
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
                  builder: (_) => AgentDashboardScreen(l10n: l10n),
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
              child: const Icon(Icons.dashboard_outlined,
                  size: 32, color: TpColors.blue),
            ),
            const SizedBox(height: 12),
            Text(
              l10n('dashboard'),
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
              child: ElevatedButton(
                key: const ValueKey('dashboardSignInButton'),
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
                style: ElevatedButton.styleFrom(
                  backgroundColor: TpColors.blue,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: Text(l10n('signInWithGoogle'),
                    style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        height: kMyLineHeight)),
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
