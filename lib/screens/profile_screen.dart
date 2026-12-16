import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n.dart';
import '../open_url.dart';
import '../services/auth_service.dart';
import '../services/telegram_service.dart';
import '../widgets.dart';
import 'agent_apply_intro_screen.dart';
import 'boost_screen.dart';
import 'dashboard_screen.dart';
import 'help_screen.dart';
import 'settings_screen.dart';
import 'wallet_screen.dart';

/// Profile tab: account header, menu, and order history.
/// No orders exist yet — the history shows an empty state, and there
/// are no fake trade stats until real trades happen.
/// Shows sign-in state (Google sign-in when signed out; name /
/// avatar / role + sign out when signed in), application status
/// from the role, and links to the Dashboard / Apply form.
class ProfileScreen extends StatelessWidget {
  final L10n l10n;

  /// My Orders: main.dart switches to the Orders tab (index 2).
  final VoidCallback onOpenOrders;

  /// Language switch: main.dart owns the language, saves the
  /// choice and rebuilds the app.
  final ValueChanged<bool> onLanguageChanged;

  const ProfileScreen({
    required this.l10n,
    required this.onOpenOrders,
    required this.onLanguageChanged,
    super.key,
  });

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
        if (auth != null && auth.isSignedIn && auth.uid != null)
          _telegramCard(context, auth.uid!),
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
                builder: (_) => DashboardScreen(
                    l10n: l10n,
                    myanmar: l10n.my,
                    onLanguageChanged: onLanguageChanged),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Telegram notifications connect card. PWA push sound /
  /// screen-off delivery is unreliable on some phones, so
  /// alerts also go to Telegram (native app, rings reliably).
  /// Not connected: Connect creates a one-time code and opens
  /// the bot link; the user taps Start in Telegram and the
  /// webhook links their chat. Connected: shows the state
  /// with a Disconnect button. Failures are shown, not
  /// swallowed.
  Widget _telegramCard(BuildContext context, String uid) {
    final telegram = context.watch<TelegramService?>();
    if (telegram == null) return const SizedBox.shrink();
    return StreamBuilder<TelegramLink?>(
      stream: telegram.watchLink(uid),
      builder: (context, snapshot) {
        final link = snapshot.data;
        final connected = link != null;
        return Card(
          key: const ValueKey('telegramCard'),
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          elevation: 0,
          color: TpColors.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: TpColors.border),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.send,
                        size: 20,
                        color:
                            connected ? TpColors.green : TpColors.blue),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        connected
                            ? l10n('telegramConnected')
                            : l10n('telegramTitle'),
                        style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            height: kMyLineHeight),
                      ),
                    ),
                    if (connected && link.username != null)
                      Text('@${link.username}',
                          style: const TextStyle(
                              fontSize: 12.5,
                              color: TpColors.muted,
                              height: kMyLineHeight)),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  snapshot.hasError
                      ? l10n('somethingWentWrong')
                      : l10n('telegramSub'),
                  style: const TextStyle(
                      fontSize: 12.5,
                      color: TpColors.muted,
                      height: kMyLineHeight),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 40,
                  child: connected
                      ? OutlinedButton(
                          key: const ValueKey('telegramDisconnectButton'),
                          onPressed: () async {
                            try {
                              await telegram.disconnect(uid);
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
                          child: Text(l10n('telegramDisconnect'),
                              style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  height: kMyLineHeight)),
                        )
                      : FilledButton(
                          key: const ValueKey('telegramConnectButton'),
                          onPressed: () async {
                            try {
                              final code =
                                  await telegram.createLinkCode(uid);
                              openExternalUrl(telegram.connectUrl(code));
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                      content:
                                          Text(l10n('telegramOpenHint'))),
                                );
                              }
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
                          child: Text(l10n('telegramConnect'),
                              style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  height: kMyLineHeight)),
                        ),
                ),
              ],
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
  /// Every other menu item does something real too — no dead
  /// buttons: My Orders opens the Orders tab, the rest push their
  /// own screen. Hairline dividers between rows, like the rate
  /// card.
  Widget _menu(BuildContext context, AuthService? auth) {
    final signedIn = auth != null && auth.isSignedIn;
    final items = <(IconData, String, VoidCallback)>[
      (Icons.receipt_long, l10n('myOrders'), onOpenOrders),
      (
        Icons.rocket_launch,
        l10n('boostListing'),
        () => _openScreen(
            context,
            BoostScreen(
                l10n: l10n,
                myanmar: l10n.my,
                onLanguageChanged: onLanguageChanged)),
      ),
      (
        Icons.account_balance_wallet,
        l10n('wallet'),
        () => _openScreen(
            context,
            WalletScreen(
                l10n: l10n,
                myanmar: l10n.my,
                onLanguageChanged: onLanguageChanged)),
      ),
      (
        Icons.settings,
        l10n('settings'),
        () => _openScreen(
          context,
          SettingsScreen(
            l10n: l10n,
            myanmar: l10n.my,
            onLanguageChanged: onLanguageChanged,
          ),
        ),
      ),
      (
        Icons.help_outline,
        l10n('help'),
        () => _openScreen(
            context,
            HelpScreen(
                l10n: l10n,
                myanmar: l10n.my,
                onLanguageChanged: onLanguageChanged)),
      ),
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
        children: _withDividers([
          if (signedIn) _agentMenuEntry(context, auth),
          ...items.map((item) => _menuTile(item.$1, item.$2, item.$3)),
        ]),
      ),
    );
  }

  /// Hairline dividers between rows (not after the last one).
  List<Widget> _withDividers(List<Widget> rows) {
    final out = <Widget>[];
    for (var i = 0; i < rows.length; i++) {
      if (i > 0) out.add(const Divider(height: 1, color: TpColors.border));
      out.add(rows[i]);
    }
    return out;
  }

  void _openScreen(BuildContext context, Widget screen) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => screen),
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
                  builder: (_) => AgentApplyIntroScreen(
                      l10n: l10n,
                      myanmar: l10n.my,
                      onLanguageChanged: onLanguageChanged),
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
        builder: (_) => DashboardScreen(
            l10n: l10n,
            myanmar: l10n.my,
            onLanguageChanged: onLanguageChanged),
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
