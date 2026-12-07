import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n.dart';
import '../services/auth_service.dart';
import '../widgets.dart';
import 'agent_apply_intro_screen.dart';
import 'dashboard_screen.dart';

/// Profile tab: account header, menu, and order history.
/// No orders exist yet — the history shows an empty state, and there
/// are no fake trade stats until real trades happen.
/// Shows sign-in state (Google sign-in when signed out; name /
/// avatar / role + sign out when signed in), application status
/// from the role, and links to the Dashboard / Apply form.
class ProfileScreen extends StatelessWidget {
  final L10n l10n;
  const ProfileScreen({required this.l10n, super.key});

  String _roleLabel(String role) => switch (role) {
        'agent' => l10n('roleAgent'),
        'agent-pending' => l10n('roleAgentPending'),
        'admin' => l10n('roleAdmin'),
        _ => l10n('roleUser'),
      };

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService?>();
    return ListView(
      children: [
        _header(context, auth),
        if (auth != null && auth.isSignedIn) _statusCard(context, auth),
        SectionTitle(l10n('profile')),
        _menu(context, auth),
        SectionTitle(l10n('orderHistory')),
        _emptyOrders(l10n),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _header(BuildContext context, AuthService? auth) {
    final user = auth?.currentUser;
    final signedIn = auth != null && auth.isSignedIn;
    final name = user?.displayName ?? user?.email;
    final photoUrl = user?.photoURL;
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: TpColors.blueLight,
                backgroundImage:
                    photoUrl != null ? NetworkImage(photoUrl) : null,
                child: photoUrl == null
                    ? const Icon(Icons.person,
                        size: 30, color: TpColors.blue)
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            signedIn
                                ? (name ?? l10n('signedInAs'))
                                : l10n('signInToContinue'),
                            style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                height: kMyLineHeight),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (signedIn) ...[
                          const SizedBox(width: 6),
                          VerifiedBadge(l10n),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      signedIn
                          ? _roleLabel(auth.currentRole)
                          : l10n('memberSince'),
                      style: const TextStyle(
                          fontSize: 12,
                          color: TpColors.muted,
                          height: kMyLineHeight),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: signedIn
                ? OutlinedButton(
                    key: const ValueKey('signOutButton'),
                    onPressed: () async {
                      try {
                        await auth.signOut();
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
                    child: Text(l10n('signOut'),
                        style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            height: kMyLineHeight)),
                  )
                : GoogleSignInButton(
                    key: const ValueKey('profileSignInButton'),
                    label: l10n('signInWithGoogle'),
                    onPressed: auth == null
                        ? () {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                  content: Text(
                                      l10n('servicesUnavailable'))),
                            );
                          }
                        : () async {
                            try {
                              await auth.signInWithGoogle();
                            } catch (_) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                      content: Text(
                                          l10n('somethingWentWrong'))),
                                );
                              }
                            }
                          },
                  ),
          ),
        ],
      ),
    );
  }

  /// Application status, derived from the role. A rejected
  /// application leaves the role as 'user' (per the schema), so a
  /// past rejection cannot be told apart from never applying —
  /// that case shows the plain user state.
  Widget _statusCard(BuildContext context, AuthService auth) {
    return StreamBuilder<String>(
      stream: auth.roleStream,
      initialData: auth.currentRole,
      builder: (context, snapshot) {
        final role = snapshot.data ?? auth.currentRole;
        final (String label, Color color) = switch (role) {
          'agent-pending' => (
              l10n('applicationPending'),
              TpColors.gold,
            ),
          'agent' => (
              l10n('applicationApproved'),
              TpColors.green,
            ),
          'admin' => (
              l10n('roleAdmin'),
              TpColors.blue,
            ),
          _ => (
              l10n('roleUser'),
              TpColors.muted,
            ),
        };
        return Card(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          elevation: 0,
          color: TpColors.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: TpColors.border),
          ),
          child: ListTile(
            dense: true,
            leading: Icon(Icons.badge_outlined, size: 20, color: color),
            title: Text('${l10n('applicationStatus')}: $label',
                style: const TextStyle(
                    fontSize: 13.5, height: kMyLineHeight)),
            trailing: const Icon(Icons.chevron_right,
                size: 18, color: TpColors.muted),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => DashboardScreen(l10n: l10n),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Profile menu. The agent entry is ONE role-conditional row
  /// (reactive via roleStream, like _statusCard, so it changes
  /// when the role changes — e.g. after approval — without a
  /// rebuild from above). The Agent tab is gone (2026-12-07), so
  /// Profile is the single home for agent actions:
  ///   signed out    -> no agent entry
  ///   role 'user'   -> "Apply to be an agent" (intro, then form)
  ///   'agent-pending' -> pending state (opens the pending view)
  ///   'agent'       -> "Agent Dashboard"
  ///   'admin'       -> "Admin Panel"
  /// The other menu items are unchanged.
  Widget _menu(BuildContext context, AuthService? auth) {
    final signedIn = auth != null && auth.isSignedIn;
    final staticItems = <(IconData, String, VoidCallback)>[
      (Icons.receipt_long, l10n('myOrders'), () {}),
      (Icons.rocket_launch, l10n('boostListing'), () {}),
      (Icons.account_balance_wallet, l10n('wallet'), () {}),
      (Icons.settings, l10n('settings'), () {}),
      (Icons.help_outline, l10n('help'), () {}),
    ];
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      elevation: 0,
      color: TpColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: TpColors.border),
      ),
      child: Column(
        children: [
          if (signedIn) _agentMenuEntry(context, auth),
          ...staticItems.map((item) => _menuTile(item.$1, item.$2, item.$3)),
        ],
      ),
    );
  }

  Widget _agentMenuEntry(BuildContext context, AuthService auth) {
    return StreamBuilder<String>(
      stream: auth.roleStream,
      initialData: auth.currentRole,
      builder: (context, snapshot) {
        final role = snapshot.data ?? auth.currentRole;
        final (IconData icon, String label, VoidCallback onTap) =
            switch (role) {
          'agent' => (
              Icons.badge_outlined,
              l10n('agentDashboard'),
              () => _openDashboard(context),
            ),
          'agent-pending' => (
              Icons.hourglass_top_outlined,
              l10n('applicationPending'),
              () => _openDashboard(context),
            ),
          'admin' => (
              Icons.admin_panel_settings_outlined,
              l10n('adminPanel'),
              () => _openDashboard(context),
            ),
          _ => (
              Icons.person_add_outlined,
              l10n('applyToBeAgent'),
              () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => AgentApplyIntroScreen(l10n: l10n),
                ),
              ),
            ),
        };
        return _menuTile(icon, label, onTap);
      },
    );
  }

  void _openDashboard(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DashboardScreen(l10n: l10n),
      ),
    );
  }

  Widget _menuTile(IconData icon, String label, VoidCallback onTap) {
    return ListTile(
      dense: true,
      leading: Icon(icon, size: 20, color: TpColors.blue),
      title: Text(label,
          style:
              const TextStyle(fontSize: 13.5, height: kMyLineHeight)),
      trailing:
          const Icon(Icons.chevron_right, size: 18, color: TpColors.muted),
      onTap: onTap,
    );
  }

  Widget _emptyOrders(L10n l10n) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      elevation: 0,
      color: TpColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: TpColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
        child: Column(
          children: [
            const Icon(Icons.receipt_long_outlined,
                size: 32, color: TpColors.muted),
            const SizedBox(height: 8),
            Text(
              l10n('noOrders'),
              style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  height: kMyLineHeight),
            ),
            const SizedBox(height: 4),
            Text(
              l10n('noOrdersSub'),
              style: const TextStyle(
                  fontSize: 12.5,
                  color: TpColors.muted,
                  height: kMyLineHeight),
            ),
          ],
        ),
      ),
    );
  }
}
