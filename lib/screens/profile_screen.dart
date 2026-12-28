import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' hide Order;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data.dart';
import '../l10n.dart';
import '../language_scope.dart';
import '../name_screening.dart';
import '../open_url.dart';
import '../services/auth_service.dart';
import '../services/boost_chat_service.dart';
import '../services/display_name_service.dart';
import '../services/orders_service.dart';
import '../services/stream_limits.dart';
import '../services/telegram_service.dart';
import '../services/verified_service.dart';
import '../widgets.dart';
import 'agent_apply_intro_screen.dart';
import 'boost_screen.dart';
import 'dashboard_screen.dart';
import 'escrow_screen.dart';
import 'help_screen.dart';
import 'legal_screen.dart';
import 'orders_screen.dart';
import 'settings_screen.dart';
import 'wallet_screen.dart';

/// Edit-name dialog body. Owns its [TextEditingController]
/// (disposed with the State, after the exit animation — a
/// controller disposed when the showDialog future completes
/// is still rebuilt by the closing route). Prefilled with the
/// current name (edited name, else the Google name being
/// replaced). Validation errors and save failures stay IN the
/// dialog; language is read live from [LanguageScope] so a
/// toggle rebuilds it in place with the typed text intact.
class _EditNameDialog extends StatefulWidget {
  final String uid;
  final String initialName;
  final L10n fallbackL10n;

  const _EditNameDialog({
    required this.uid,
    required this.initialName,
    required this.fallbackL10n,
  });

  @override
  State<_EditNameDialog> createState() => _EditNameDialogState();
}

class _EditNameDialogState extends State<_EditNameDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialName);
  String? _errorKey;
  bool _busy = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final error = validateEditedDisplayName(_controller.text);
    if (error != null) {
      setState(() => _errorKey = switch (error) {
            DisplayNameError.tooShort => 'nameTooShort',
            DisplayNameError.tooLong => 'nameTooLong',
            DisplayNameError.reserved => 'nameNotAllowed',
          });
      return;
    }
    setState(() {
      _busy = true;
      _errorKey = null;
    });
    try {
      DisplayNameService? svc;
      try {
        svc = context.read<DisplayNameService?>();
      } catch (_) {
        svc = null;
      }
      await (svc ?? FirestoreDisplayNameService())
          .updateDisplayName(uid: widget.uid, name: _controller.text);
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _errorKey = 'nameUpdateFailed';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = LanguageScope.l10nOf(context, widget.fallbackL10n);
    return AlertDialog(
      key: const ValueKey('editNameDialog'),
      title: Text(l10n('editName'),
          style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              height: kMyLineHeight)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const ValueKey('editNameField'),
            controller: _controller,
            autofocus: true,
            enabled: !_busy,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _busy ? null : _save(),
            onChanged: (_) {
              if (_errorKey != null) setState(() => _errorKey = null);
            },
            decoration: InputDecoration(
              labelText: l10n('displayName'),
              errorText: _errorKey == null ? null : l10n(_errorKey!),
              errorMaxLines: 3,
            ),
            style: const TextStyle(fontSize: 14.5, height: kMyLineHeight),
          ),
          const SizedBox(height: 8),
          Text(l10n('displayNameNote'),
              style: const TextStyle(
                  fontSize: 12,
                  color: TpColors.muted,
                  height: kMyLineHeight)),
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('editNameCancelButton'),
          onPressed:
              _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(l10n('cancel'),
              style: const TextStyle(height: kMyLineHeight)),
        ),
        FilledButton(
          key: const ValueKey('editNameSaveButton'),
          onPressed: _busy ? null : _save,
          child: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : Text(l10n('save'),
                  style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      height: kMyLineHeight)),
        ),
      ],
    );
  }
}

/// Profile tab with two in-Profile sub-tabs: Profile (clean
/// account header + menu only) and Finance (role-based finance
/// dashboard: totals, monthly summary, full history). Trading
/// stats/history deliberately do NOT mix into the main Profile
/// page (Gary, 2026-12-21).
class ProfileScreen extends StatefulWidget {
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

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  int _tab = 0; // 0 Profile, 1 Finance

  String _roleLabel(L10n l10n, String role) => switch (role) {
        'agent' => l10n('roleAgent'),
        'agent-pending' => l10n('roleAgentPending'),
        'admin' => l10n('roleAdmin'),
        _ => l10n('roleUser'),
      };

  /// One bad section must never grey the whole tab: a section
  /// that throws while building degrades to a small error card,
  /// header/menu/other sections stay. (Layout-phase failures are
  /// caught by the bounded TpErrorCard installed in main().)
  Widget _safe(Widget Function() build) {
    try {
      return build();
    } catch (_) {
      return const TpErrorCard();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = LanguageScope.l10nOf(context, widget.l10n);
    final auth = context.watch<AuthService?>();
    final signedIn = auth != null && auth.isSignedIn && auth.uid != null;
    return ListView(
      children: [
        _tabBar(l10n),
        if (_tab == 0) ...[
          _safe(() => _header(context, auth)),
          if (auth != null && auth.isSignedIn)
            _safe(() => _statusCard(context, auth)),
          if (signedIn) _safe(() => _telegramCard(context, auth.uid!)),
          SectionTitle(l10n('profile')),
          _safe(() => _menu(context, auth)),
        ] else if (signedIn)
          _safe(() => _ProfileStatsSection(
              l10n: l10n,
              auth: auth,
              onLanguageChanged: widget.onLanguageChanged))
        else
          _safe(() => _emptyFinance(l10n)),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _tabBar(L10n l10n) {
    Widget tab(int i, IconData icon, String label, Key key) {
      final selected = _tab == i;
      return Expanded(
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(10),
          onTap: () => setState(() => _tab = i),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 9),
            decoration: BoxDecoration(
              color: selected ? TpColors.blue : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon,
                    size: 17,
                    color: selected ? Colors.white : TpColors.blue),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color:
                              selected ? Colors.white : TpColors.blue,
                          height: kMyLineHeight)),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: TpColors.blueLight,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: TpColors.border),
      ),
      child: Row(children: [
        tab(0, Icons.person_outline, l10n('profile'),
            const ValueKey('profileSubTab')),
        tab(1, Icons.account_balance_wallet_outlined, l10n('finance'),
            const ValueKey('financeSubTab')),
      ]),
    );
  }

  Widget _emptyFinance(L10n l10n) {
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      elevation: 0,
      color: TpColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: TpColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
        child: Column(children: [
          const Icon(Icons.account_balance_wallet_outlined,
              size: 32, color: TpColors.muted),
          const SizedBox(height: 8),
          Text(l10n('financeSignIn'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  height: kMyLineHeight)),
        ]),
      ),
    );
  }

  Widget _header(BuildContext context, AuthService? auth) {
    final l10n = LanguageScope.l10nOf(context, widget.l10n);
    final user = auth?.currentUser;
    final signedIn = auth != null && auth.isSignedIn;
    // Never the email as a public name (re-audit H4): a missing
    // or impersonating Google name shows the generic label.
    final name = safeDisplayName(auth?.currentDisplayName,
        fallback: l10n('trustPayUser'));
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
                                ? name
                                : l10n('signInToContinue'),
                            style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                height: kMyLineHeight),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (signedIn && auth.currentVerified) ...[
                          const SizedBox(width: 6),
                          GreenMark(l10n),
                        ],
                        // Edit display name (Gary 2026-12-22):
                        // agents were stuck with the
                        // email-derived Google name.
                        if (signedIn)
                          IconButton(
                            key: const ValueKey('editNameButton'),
                            tooltip: l10n('editName'),
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                                minWidth: 36, minHeight: 36),
                            icon: const Icon(Icons.edit_outlined,
                                size: 18, color: TpColors.blue),
                            onPressed: () =>
                                _showEditNameDialog(context, auth),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      signedIn
                          ? _roleLabel(l10n, auth.currentRole)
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
          // No Sign out button in Profile (Gary 2026-12-24);
          // auth.signOut() itself stays in AuthService.
          if (!signedIn) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: GoogleSignInButton(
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
          // Legal links at the sign-in point: readable before
          // signing in (also in the Profile menu below).
          if (!signedIn)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton(
                  key: const ValueKey('signInPrivacyLink'),
                  onPressed: () => _openScreen(
                      context,
                      PrivacyScreen(
                          l10n: l10n,
                          myanmar: l10n.my,
                          onLanguageChanged: widget.onLanguageChanged)),
                  child: Text(l10n('privacyPolicy'),
                      style: const TextStyle(
                          fontSize: 12.5, height: kMyLineHeight)),
                ),
                const Text('·',
                    style: TextStyle(color: TpColors.muted)),
                TextButton(
                  key: const ValueKey('signInTermsLink'),
                  onPressed: () => _openScreen(
                      context,
                      TermsScreen(
                          l10n: l10n,
                          myanmar: l10n.my,
                          onLanguageChanged: widget.onLanguageChanged)),
                  child: Text(l10n('termsOfUse'),
                      style: const TextStyle(
                          fontSize: 12.5, height: kMyLineHeight)),
                ),
              ],
            ),
        ],
      ),
    );
  }

  /// Edit display name dialog (Gary 2026-12-22). Success
  /// closes it and confirms with a snackbar; validation and
  /// save failures stay inside the dialog (see
  /// [_EditNameDialog]) — never silent.
  Future<void> _showEditNameDialog(
      BuildContext context, AuthService auth) async {
    final uid = auth.uid;
    if (uid == null) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _EditNameDialog(
        uid: uid,
        initialName: auth.currentDisplayName?.trim() ?? '',
        fallbackL10n: widget.l10n,
      ),
    );
    if (saved == true && context.mounted) {
      final l10n = LanguageScope.l10nOf(context, widget.l10n);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n('nameUpdated'))),
      );
    }
  }

  /// Application status, derived from the role. A rejected
  /// application leaves the role as 'user' (per the schema), so a
  /// past rejection cannot be told apart from never applying —
  /// that case shows the plain user state.
  Widget _statusCard(BuildContext context, AuthService auth) {
    final l10n = LanguageScope.l10nOf(context, widget.l10n);
    return _LiveStream<String>(
      streamFactory: () => auth.roleStream,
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
                    onLanguageChanged: widget.onLanguageChanged),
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
    final l10n = LanguageScope.l10nOf(context, widget.l10n);
    final telegram = context.watch<TelegramService?>();
    if (telegram == null) return const SizedBox.shrink();
    return _LiveStream<TelegramLink?>(
      // Keyed by uid: a different account must resubscribe.
      key: ValueKey('telegramLink-$uid'),
      streamFactory: () => telegram.watchLink(uid),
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
                      Flexible(
                        child: Text('@${link.username}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 12.5,
                                color: TpColors.muted,
                                height: kMyLineHeight)),
                      ),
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
    final l10n = LanguageScope.l10nOf(context, widget.l10n);
    final signedIn = auth != null && auth.isSignedIn;
    final items = <(IconData, String, VoidCallback)>[
      (Icons.receipt_long, l10n('myOrders'), widget.onOpenOrders),
      (
        Icons.account_balance_wallet,
        l10n('wallet'),
        () => _openScreen(
            context,
            WalletScreen(
                l10n: l10n,
                myanmar: l10n.my,
                onLanguageChanged: widget.onLanguageChanged)),
      ),
      (
        Icons.settings,
        l10n('settings'),
        () => _openScreen(
          context,
          SettingsScreen(
            l10n: l10n,
            myanmar: l10n.my,
            onLanguageChanged: widget.onLanguageChanged,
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
                onLanguageChanged: widget.onLanguageChanged)),
      ),
      (
        Icons.privacy_tip_outlined,
        l10n('privacyPolicy'),
        () => _openScreen(
            context,
            PrivacyScreen(
                l10n: l10n,
                myanmar: l10n.my,
                onLanguageChanged: widget.onLanguageChanged)),
      ),
      (
        Icons.description_outlined,
        l10n('termsOfUse'),
        () => _openScreen(
            context,
            TermsScreen(
                l10n: l10n,
                myanmar: l10n.my,
                onLanguageChanged: widget.onLanguageChanged)),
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
          _menuTile(items.first.$1, items.first.$2, items.first.$3),
          _boostMenuTile(context, auth),
          ...items.skip(1).map(
              (item) => _menuTile(item.$1, item.$2, item.$3)),
        ]),
      ),
    );
  }

  /// Boost menu row with the Boost-chat unread badge, so an
  /// Admin reply is visible before opening the Boost screen.
  Widget _boostMenuTile(BuildContext context, AuthService? auth) {
    final l10n = LanguageScope.l10nOf(context, widget.l10n);
    void open() => _openScreen(
          context,
          BoostScreen(
            l10n: l10n,
            myanmar: l10n.my,
            onLanguageChanged: widget.onLanguageChanged,
          ),
        );
    if (auth == null || !auth.isSignedIn || auth.uid == null) {
      return _menuTile(Icons.rocket_launch, l10n('boostListing'), open);
    }
    final service =
        context.watch<BoostChatService?>() ?? FirestoreBoostChatService();
    final Stream<int> unread = auth.isAdmin
        ? service.watchAllThreads().map(
              (threads) => threads.fold<int>(
                0,
                (total, t) => total + t.adminUnreadCount,
              ),
            )
        : service
            .watchThread(auth.uid!)
            .map((thread) => thread?.userUnreadCount ?? 0);
    return StreamBuilder<int>(
      stream: unread,
      builder: (context, snapshot) => _menuTile(
        Icons.rocket_launch,
        l10n('boostListing'),
        open,
        badgeCount: snapshot.data ?? 0,
        badgeKey: const ValueKey('profileBoostUnreadBadge'),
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
    final l10n = LanguageScope.l10nOf(context, widget.l10n);
    return _LiveStream<String>(
      streamFactory: () => auth.roleStream,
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
                      onLanguageChanged: widget.onLanguageChanged),
                ),
              ),
            ),
        };
        return _menuTile(icon, label, onTap);
      },
    );
  }

  void _openDashboard(BuildContext context) {
    final l10n = LanguageScope.l10nOf(context, widget.l10n);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DashboardScreen(
            l10n: l10n,
            myanmar: l10n.my,
            onLanguageChanged: widget.onLanguageChanged),
      ),
    );
  }

  Widget _menuTile(IconData icon, String label, VoidCallback onTap,
      {int badgeCount = 0, Key? badgeKey}) {
    return ListTile(
      dense: true,
      leading: Icon(icon, size: 20, color: TpColors.blue),
      title: Text(label,
          style:
              const TextStyle(fontSize: 13.5, height: kMyLineHeight)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (badgeCount > 0) ...[
            TpCountBadge(key: badgeKey, count: badgeCount),
            const SizedBox(width: 6),
          ],
          const Icon(Icons.chevron_right, size: 18, color: TpColors.muted),
        ],
      ),
      onTap: onTap,
    );
  }

}

/// Role-based trading totals computed from the role-scoped
/// orders stream. Only COMPLETED orders count toward volume
/// (exchange value, fee excluded); open orders are counted
/// separately. Account sales (seller in the agentId slot) are
/// included for users and agents.
class ProfileStats {
  final int boughtMmk;
  final int soldMmk;
  final int tradedMmk;
  final int feesMmk;
  final int completedCount;
  final int openCount;
  final int asBuyerMmk;
  final int asBuyerCount;
  final int cancelledCount;
  final int agentSoldMmk;
  final int agentBoughtMmk;
  final int moneyMmk;
  final int accountMmk;
  final Map<String, int> currencyMmk;
  const ProfileStats({
    this.boughtMmk = 0,
    this.soldMmk = 0,
    this.tradedMmk = 0,
    this.feesMmk = 0,
    this.completedCount = 0,
    this.openCount = 0,
    this.asBuyerMmk = 0,
    this.asBuyerCount = 0,
    this.cancelledCount = 0,
    this.agentSoldMmk = 0,
    this.agentBoughtMmk = 0,
    this.moneyMmk = 0,
    this.accountMmk = 0,
    this.currencyMmk = const {},
  });

  /// Completed share of finished (completed+cancelled/refunded).
  double get successRate {
    final finished = completedCount + cancelledCount;
    return finished == 0 ? 0 : completedCount / finished;
  }
}

ProfileStats computeProfileStats(
    List<Order> orders, String uid, String role) {
  final seen = <String>{};
  final all = orders.where((o) => o.id.isEmpty || seen.add(o.id)).toList();
  final completed = all.where((o) => o.status == 'completed').toList();
  final open = all.where((o) => !isFinalOrder(o)).length;
  int sum(Iterable<Order> os) => os.fold(0, (a, o) => a + o.exchangeMmk);
  int fees(Iterable<Order> os) => os.fold(0, (a, o) => a + o.feeMmk);
  bool cancelled(Order o) => o.status == 'cancelled' || o.status == 'refunded';
  if (role == 'admin') {
    final currency = <String, int>{};
    for (final o in completed.where((o) => !o.isAccount)) {
      currency[o.currency] = (currency[o.currency] ?? 0) + o.exchangeMmk;
    }
    return ProfileStats(
      tradedMmk: sum(completed),
      feesMmk: fees(completed),
      completedCount: completed.length,
      openCount: open,
      cancelledCount: all.where(cancelled).length,
      moneyMmk: sum(completed.where((o) => !o.isAccount)),
      accountMmk: sum(completed.where((o) => o.isAccount)),
      currencyMmk: currency,
    );
  }
  final asAgent = completed.where((o) => o.resolvedAgentId == uid).toList();
  final asBuyer = completed.where((o) => o.buyerId == uid).toList();
  if (role == 'agent') {
    return ProfileStats(
      tradedMmk: sum(asAgent),
      feesMmk: fees(asBuyer),
      completedCount: asAgent.length,
      openCount: open,
      asBuyerMmk: sum(asBuyer),
      asBuyerCount: asBuyer.length,
      cancelledCount: all
          .where((o) => o.resolvedAgentId == uid && cancelled(o))
          .length,
      agentSoldMmk:
          sum(asAgent.where((o) => o.direction == 'buy' || o.isAccount)),
      agentBoughtMmk:
          sum(asAgent.where((o) => o.direction != 'buy' && !o.isAccount)),
    );
  }
  final bought = asBuyer.where((o) => o.direction == 'buy');
  final sold = [
    ...asBuyer.where((o) => o.direction != 'buy' && !o.isAccount),
    ...asAgent.where((o) => o.isAccount),
  ];
  final mine = {...asBuyer.map((o) => o.id), ...sold.map((o) => o.id)};
  return ProfileStats(
    boughtMmk: sum(bought),
    soldMmk: sum(sold),
    feesMmk: fees(asBuyer),
    completedCount: mine.length,
    openCount: open,
    cancelledCount: all
        .where((o) =>
            (o.buyerId == uid || o.resolvedAgentId == uid) && cancelled(o))
        .length,
  );
}

/// One agent row in Admin Finance: completed volume as
/// agent/seller + 1% fee generated.
class AgentFinance {
  final String uid;
  final String name;
  final bool verified;
  final int volumeMmk;
  final int feeMmk;
  final int completedCount;
  const AgentFinance({
    required this.uid,
    required this.name,
    required this.verified,
    required this.volumeMmk,
    required this.feeMmk,
    required this.completedCount,
  });
}

/// Per-agent completed volume/fee, sorted volume desc.
/// [agents] is uid -> (name, verified) from users docs;
/// agents with no completed trades still list at zero.
List<AgentFinance> computeAgentFinance(
    List<Order> orders, Map<String, (String, bool)> agents) {
  final seen = <String>{};
  final completed = orders
      .where((o) => o.id.isEmpty || seen.add(o.id))
      .where((o) => o.status == 'completed');
  final vol = <String, int>{}, fee = <String, int>{}, cnt = <String, int>{};
  for (final o in completed) {
    final id = o.resolvedAgentId;
    if (!agents.containsKey(id)) continue;
    vol[id] = (vol[id] ?? 0) + o.exchangeMmk;
    fee[id] = (fee[id] ?? 0) + o.feeMmk;
    cnt[id] = (cnt[id] ?? 0) + 1;
  }
  final out = agents.entries
      .map((e) => AgentFinance(
            uid: e.key,
            name: e.value.$1,
            verified: e.value.$2,
            volumeMmk: vol[e.key] ?? 0,
            feeMmk: fee[e.key] ?? 0,
            completedCount: cnt[e.key] ?? 0,
          ))
      .toList()
    ..sort((a, b) => b.volumeMmk.compareTo(a.volumeMmk));
  return out;
}

/// Completed exchange volume per month for the last [months]
/// months, oldest first, anchored on the latest completed
/// order (so real data always shows) or now when empty.
/// Legacy orders without createdAt are skipped here only.
List<(DateTime, int)> monthlyVolume(List<Order> orders,
    {int months = 6, String? uid, String role = 'admin'}) {
  final seen = <String>{};
  var completed = orders
      .where((o) => o.id.isEmpty || seen.add(o.id))
      .where((o) => o.status == 'completed' && o.createdAt != null);
  if (role == 'agent' && uid != null) {
    completed = completed.where((o) => o.resolvedAgentId == uid);
  } else if (role != 'admin' && uid != null) {
    completed =
        completed.where((o) => o.buyerId == uid || o.resolvedAgentId == uid);
  }
  final list = completed.toList();
  final anchor = list.isEmpty
      ? DateTime.now()
      : list.map((o) => o.createdAt!).reduce((a, b) => a.isAfter(b) ? a : b);
  final out = <(DateTime, int)>[];
  for (var i = months - 1; i >= 0; i--) {
    final month = DateTime(anchor.year, anchor.month - i);
    final total = list
        .where((o) =>
            o.createdAt!.year == month.year &&
            o.createdAt!.month == month.month)
        .fold(0, (a, o) => a + o.exchangeMmk);
    out.add((month, total));
  }
  return out;
}

/// Finance dashboard (summary + monthly + full history), fed by the same
/// role-scoped stream as the Orders tab (admin all; everyone
/// else incoming-as-agent/seller merged with own-as-buyer, so
/// account sales show too). Stateful so the stream is created
/// once per role/uid, not on every rebuild.
class _ProfileStatsSection extends StatefulWidget {
  final L10n l10n;
  final AuthService auth;
  final ValueChanged<bool> onLanguageChanged;
  const _ProfileStatsSection(
      {required this.l10n,
      required this.auth,
      required this.onLanguageChanged});
  @override
  State<_ProfileStatsSection> createState() => _ProfileStatsSectionState();
}

class _ProfileStatsSectionState extends State<_ProfileStatsSection> {
  String? _key;
  Stream<List<Order>> Function()? _factory;

  // The orders subscription is owned here, NOT handed to a
  // StreamBuilder: the stream is single-subscription, and
  // the Profile ListView disposes + remounts this section
  // while scrolling (taller menu, 2026-12-20) — a remounted
  // StreamBuilder re-listening to a cached stream throws
  // 'Stream has already been listened to' and breaks the
  // sliver. Owning it means dispose cancels and a remount
  // (new State) creates a fresh stream via _factory.
  StreamSubscription<List<Order>>? _sub;
  List<Order> _orders = const [];
  bool _ordersError = false;
  String? _pendingKey;
  final Set<String> _markBusy = {};

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _subscribe(String key) {
    if (_pendingKey == key) return;
    _pendingKey = key;
    // Start after the frame: subscribing (and the setState
    // its first event triggers) must not happen in build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _key != key) return;
      _pendingKey = null;
      _sub?.cancel();
      try {
        _sub = _factory!().listen(
          (orders) {
            if (mounted) {
              setState(() {
                _orders = orders;
                _ordersError = false;
              });
            }
          },
          onError: (_) {
            if (mounted) setState(() => _ordersError = true);
          },
        );
      } catch (_) {
        if (mounted) setState(() => _ordersError = true);
      }
    });
  }

  L10n get l10n => LanguageScope.l10nOf(context, widget.l10n);

  @override
  Widget build(BuildContext context) {
    final ordersService = context.watch<OrdersService?>();
    if (ordersService == null) return const SizedBox.shrink();
    return StreamBuilder<String>(
      stream: widget.auth.roleStream,
      initialData: widget.auth.currentRole,
      builder: (context, roleSnap) {
        final role = roleSnap.data ?? widget.auth.currentRole;
        final uid = widget.auth.uid ?? '';
        final key = '$role/$uid';
        if (_key != key) {
          _key = key;
          _orders = const [];
          _ordersError = false;
          _factory = () => (widget.auth.isAdmin || role == 'admin')
              ? ordersService.watchAllOrders()
              : mergeOrderStreams(
                  ordersService.watchOrdersForAgent(uid),
                  ordersService.watchOrdersForBuyer(uid));
          _subscribe(key);
        }
        if (_ordersError) return _errorLine();
        // Never let a malformed legacy order take the whole
        // Profile tab down as a release grey ErrorWidget
        // (Gary's phone, 2026-12-18): stats/history failures
        // degrade to a visible error line, header/menu stay.
        try {
          return _statsAndHistory(context, _orders, uid, role);
        } catch (_) {
          return _errorLine();
        }
      },
    );
  }

  Widget _errorLine() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Text(l10n('somethingWentWrong'),
            style: const TextStyle(
                fontSize: 12.5,
                color: TpColors.muted,
                height: kMyLineHeight)),
      );

  Widget _safeSection(Widget Function() build) {
    try {
      return build();
    } catch (_) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: TpErrorCard(),
      );
    }
  }

  Widget _statsAndHistory(BuildContext context, List<Order> orders,
      String uid, String role) {
    final stats = computeProfileStats(orders, uid, role);
    final seen = <String>{};
    final history = orders.where((o) => o.id.isEmpty || seen.add(o.id)).toList()
      ..sort((a, b) => (b.createdAt ?? DateTime(2000))
          .compareTo(a.createdAt ?? DateTime(2000)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(l10n('finance')),
        _safeSection(() => _statsCard(role, stats)),
        SectionTitle(l10n('monthlySummary')),
        _safeSection(() => _monthlyCard(orders, uid, role)),
        if (role == 'admin') _safeSection(() => _adminSplitCard(stats)),
        if (role == 'admin') ...[
          SectionTitle(l10n('agentsFinance')),
          _safeSection(() => _adminAgentsSection(orders)),
        ],
        SectionTitle(l10n('orderHistory')),
        if (history.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(l10n('noHistoryOrders'),
                style: const TextStyle(
                    fontSize: 12.5,
                    color: TpColors.muted,
                    height: kMyLineHeight)),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(children: [
              for (var i = 0; i < history.length; i++)
                _safeRow(context, history[i], i),
            ]),
          ),
      ],
    );
  }

  Widget _cardShell({required Key key, required Widget child}) {
    return Card(
      key: key,
      margin: const EdgeInsets.symmetric(horizontal: 16),
      elevation: 0,
      color: TpColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: TpColors.border),
      ),
      child: Padding(padding: const EdgeInsets.all(12), child: child),
    );
  }

  Widget _monthlyCard(List<Order> orders, String uid, String role) {
    final months = monthlyVolume(orders, uid: uid, role: role);
    final maxV = months.fold(0, (a, m) => m.$2 > a ? m.$2 : a);
    return _cardShell(
      key: const ValueKey('financeMonthlyCard'),
      child: Column(children: [
        for (final (month, total) in months)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              SizedBox(
                width: 62,
                child: Text(
                    '${month.month.toString().padLeft(2, '0')}/${month.year}',
                    style: const TextStyle(
                        fontSize: 12,
                        color: TpColors.muted,
                        height: kMyLineHeight)),
              ),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: maxV == 0 ? 0 : total / maxV,
                    minHeight: 10,
                    backgroundColor: TpColors.blueLight,
                    color: TpColors.blue,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(formatMmk(total),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        height: kMyLineHeight)),
              ),
            ]),
          ),
      ]),
    );
  }

  Widget _adminSplitCard(ProfileStats s) {
    final currencies = s.currencyMmk.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    Widget row(String label, int value, Color color) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Expanded(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      const TextStyle(fontSize: 12.5, height: kMyLineHeight)),
            ),
            Text('${formatMmk(value)} MMK',
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: color,
                    height: kMyLineHeight)),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: _cardShell(
        key: const ValueKey('financeAdminSplitCard'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            row(l10n('moneyTrades'), s.moneyMmk, TpColors.blue),
            row(l10n('accountTrades'), s.accountMmk, TpColors.gold),
            if (currencies.isNotEmpty) ...[
              const Divider(height: 16, color: TpColors.border),
              Text(l10n('currencySplit'),
                  style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: TpColors.muted,
                      height: kMyLineHeight)),
              for (final e in currencies) row(e.key, e.value, TpColors.green),
            ],
          ],
        ),
      ),
    );
  }


  Widget _adminAgentsSection(List<Order> orders) {
    Stream<QuerySnapshot<Map<String, dynamic>>>? stream;
    try {
      stream = FirebaseFirestore.instance
          .collection('users')
          .where('role', isEqualTo: 'agent')
          .limit(kApprovedAgentsLimit)
          .snapshots();
    } catch (_) {
      stream = null;
    }
    if (stream == null) return _errorLine();
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: stream,
      builder: (context, snap) {
        if (snap.hasError) return _errorLine();
        final agents = <String, (String, bool)>{};
        for (final d in snap.data?.docs ?? const []) {
          final data = d.data();
          agents[d.id] = (
            safeDisplayName(data['displayName'] as String?,
                fallback: l10n('trustPayUser')),
            data['verified'] == true,
          );
        }
        return AdminAgentsFinanceCard(
          l10n: l10n,
          rows: computeAgentFinance(orders, agents),
          busyUids: _markBusy,
          onToggle: _setGreenMarkFinance,
        );
      },
    );
  }

  Future<void> _setGreenMarkFinance(String uid, bool verified) async {
    setState(() => _markBusy.add(uid));
    try {
      final svc =
          context.read<VerifiedService?>() ?? FirestoreVerifiedService();
      await svc.setVerified(uid, verified);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                l10n(verified ? 'greenMarkGranted' : 'greenMarkRemoved'))));
      }
    } catch (e) {
      if (mounted) {
        final code = e is FirebaseException ? ' (${e.code})' : '';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('${l10n('somethingWentWrong')}$code')));
      }
    } finally {
      if (mounted) setState(() => _markBusy.remove(uid));
    }
  }

  Widget _statsCard(String role, ProfileStats s) {
    String mmk(int v) => '${formatMmk(v)} MMK';
    final tiles = <(String, String, Color)>[
      if (role == 'admin') ...[
        (l10n('platformVolume'), mmk(s.tradedMmk), TpColors.blue),
        (l10n('feesCollected'), mmk(s.feesMmk), TpColors.gold),
      ] else if (role == 'agent') ...[
        (l10n('totalTraded'), mmk(s.tradedMmk), TpColors.blue),
        (l10n('agentSold'), mmk(s.agentSoldMmk), TpColors.green),
        (l10n('agentBought'), mmk(s.agentBoughtMmk), TpColors.red),
        (l10n('successRate'), '${(s.successRate * 100).round()}%', TpColors.gold),
        if (s.asBuyerCount > 0)
          (l10n('asBuyer'), '${mmk(s.asBuyerMmk)} (${s.asBuyerCount})',
              TpColors.blue),
      ] else ...[
        (l10n('totalBought'), mmk(s.boughtMmk), TpColors.green),
        (l10n('totalSold'), mmk(s.soldMmk), TpColors.red),
        (l10n('feesPaid'), mmk(s.feesMmk), TpColors.gold),
      ],
      (l10n('completedOrdersCount'), '${s.completedCount}', TpColors.blue),
      (l10n('openOrdersCount'), '${s.openCount}', TpColors.blue),
      (l10n('cancelledOrders'), '${s.cancelledCount}', TpColors.red),
    ];
    return _cardShell(
      key: const ValueKey('profileStatsCard'),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: tiles
            .map((t) => SizedBox(
                  width: 150,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.$1,
                          style: const TextStyle(
                              fontSize: 12,
                              color: TpColors.muted,
                              height: kMyLineHeight)),
                      const SizedBox(height: 2),
                      Text(t.$2,
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: t.$3,
                              height: kMyLineHeight)),
                    ],
                  ),
                ))
            .toList(),
      ),
    );
  }

  Widget _safeRow(BuildContext context, Order order, int index) {
    try {
      return _historyRow(context, order, index);
    } catch (_) {
      return const TpErrorCard();
    }
  }

  Widget _historyRow(BuildContext context, Order order, int index) {
    final d = order.createdAt;
    final date = d == null
        ? '—'
        : '${d.day.toString().padLeft(2, '0')}/'
            '${d.month.toString().padLeft(2, '0')}/${d.year}';
    final title = order.isAccount
        ? order.title
        : '${order.direction == 'buy' ? l10n('buy') : l10n('sell')} '
            '${formatForeign(order.amount)} ${order.currency}';
    return Card(
      key: ValueKey('profileHistory_${index}_${order.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      color: TpColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: TpColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => PushedEscrowScreen(
              l10n: l10n,
              order: order,
              orderId: order.id.isEmpty ? null : order.id,
              myanmar: l10n.my,
              onLanguageChanged: widget.onLanguageChanged,
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            height: kMyLineHeight)),
                    Text('$date · ${formatMmk(order.totalMmk)} MMK',
                        style: const TextStyle(
                            fontSize: 12,
                            color: TpColors.muted,
                            height: kMyLineHeight)),
                  ],
                ),
              ),
              Flexible(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: TpColors.blueLight,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(l10n.orderStatus(order.status),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: TpColors.blue,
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

/// StreamBuilder replacement for sections inside the Profile
/// ListView. A plain StreamBuilder created in a Stateless
/// build is cached in the ListView children; when the sliver
/// disposes and remounts it while scrolling, it re-listens
/// to the SAME single-subscription stream and throws 'Stream
/// has already been listened to', breaking the sliver
/// (surfaced 2026-12-20 when the menu grew by the
/// Privacy/Terms rows). This wrapper subscribes in initState
/// via a factory, so every mount gets a fresh stream, and
/// cancels in dispose. It deliberately does NOT resubscribe
/// when the parent rebuilds with a new closure — callers
/// whose stream identity changes (Telegram uid) pass a key.
class _LiveStream<T> extends StatefulWidget {
  final Stream<T> Function() streamFactory;
  final T? initialData;
  final AsyncWidgetBuilder<T> builder;

  const _LiveStream({
    required this.streamFactory,
    this.initialData,
    required this.builder,
    super.key,
  });

  @override
  State<_LiveStream<T>> createState() => _LiveStreamState<T>();
}

class _LiveStreamState<T> extends State<_LiveStream<T>> {
  StreamSubscription<T>? _sub;
  late AsyncSnapshot<T> _snapshot;

  @override
  void initState() {
    super.initState();
    _snapshot = widget.initialData == null
        ? AsyncSnapshot<T>.waiting()
        : AsyncSnapshot<T>.withData(
            ConnectionState.waiting, widget.initialData as T);
    try {
      _sub = widget.streamFactory().listen(
        (data) {
          if (mounted) {
            setState(() => _snapshot = AsyncSnapshot<T>.withData(
                ConnectionState.active, data));
          }
        },
        onError: (Object error) {
          if (mounted) {
            setState(() => _snapshot = AsyncSnapshot<T>.withError(
                ConnectionState.active, error));
          }
        },
      );
    } catch (error) {
      _snapshot = AsyncSnapshot<T>.withError(
          ConnectionState.active, error);
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _snapshot);
}


/// Admin Finance agents card: every agent, volume + fee,
/// green-mark toggle, totals row. Public for widget tests.
class AdminAgentsFinanceCard extends StatelessWidget {
  final L10n l10n;
  final List<AgentFinance> rows;
  final Set<String> busyUids;
  final void Function(String uid, bool verified) onToggle;
  const AdminAgentsFinanceCard({
    required this.l10n,
    required this.rows,
    required this.busyUids,
    required this.onToggle,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final totalVol = rows.fold(0, (a, r) => a + r.volumeMmk);
    final totalFee = rows.fold(0, (a, r) => a + r.feeMmk);
    Widget amounts(int vol, int fee, {bool bold = false}) => Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text('${formatMmk(vol)} MMK',
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: bold ? FontWeight.w800 : FontWeight.w700,
                    color: TpColors.blueDark,
                    height: kMyLineHeight)),
            Text('${l10n('feeGenerated')}: ${formatMmk(fee)} MMK',
                style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
                    color: TpColors.gold,
                    height: kMyLineHeight)),
          ],
        );
    return Card(
      key: const ValueKey('financeAgentsCard'),
      margin: const EdgeInsets.symmetric(horizontal: 16),
      elevation: 0,
      color: TpColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: TpColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Text(l10n('agent'),
                    style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: TpColors.muted,
                        height: kMyLineHeight)),
              ),
              Text(l10n('tradingVolume'),
                  style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: TpColors.muted,
                      height: kMyLineHeight)),
            ]),
            const Divider(height: 16, color: TpColors.border),
            if (rows.isEmpty)
              Text(l10n('noApprovedAgents'),
                  style: const TextStyle(
                      fontSize: 12.5,
                      color: TpColors.muted,
                      height: kMyLineHeight)),
            for (final r in rows) ...[
              Row(
                key: ValueKey('financeAgent_${r.uid}'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        NameWithGreenMark(
                          name: r.name,
                          verified: r.verified,
                          l10n: l10n,
                          style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              height: kMyLineHeight),
                        ),
                        GreenMarkToggle(
                          l10n: l10n,
                          verified: r.verified,
                          onChanged: busyUids.contains(r.uid)
                              ? null
                              : (v) => onToggle(r.uid, v),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  amounts(r.volumeMmk, r.feeMmk),
                ],
              ),
              const Divider(height: 14, color: TpColors.border),
            ],
            Row(children: [
              Expanded(
                child: Text(l10n('total'),
                    style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        height: kMyLineHeight)),
              ),
              amounts(totalVol, totalFee, bold: true),
            ]),
          ],
        ),
      ),
    );
  }
}
