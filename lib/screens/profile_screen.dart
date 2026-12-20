import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data.dart';
import '../l10n.dart';
import '../language_scope.dart';
import '../name_screening.dart';
import '../open_url.dart';
import '../services/auth_service.dart';
import '../services/orders_service.dart';
import '../services/telegram_service.dart';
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
    final l10n = LanguageScope.l10nOf(context, this.l10n);
    final auth = context.watch<AuthService?>();
    return ListView(
      children: [
        _safe(() => _header(context, auth)),
        if (auth != null && auth.isSignedIn)
          _safe(() => _statusCard(context, auth)),
        if (auth != null && auth.isSignedIn && auth.uid != null)
          _safe(() => _ProfileStatsSection(
              l10n: l10n, auth: auth, onLanguageChanged: onLanguageChanged)),
        if (auth != null && auth.isSignedIn && auth.uid != null)
          _safe(() => _telegramCard(context, auth.uid!)),
        SectionTitle(l10n('profile')),
        _safe(() => _menu(context, auth)),
        if (auth == null || !auth.isSignedIn) ...[
          SectionTitle(l10n('orderHistory')),
          _emptyOrders(l10n),
        ],
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _header(BuildContext context, AuthService? auth) {
    final l10n = LanguageScope.l10nOf(context, this.l10n);
    final user = auth?.currentUser;
    final signedIn = auth != null && auth.isSignedIn;
    // Never the email as a public name (re-audit H4): a missing
    // or impersonating Google name shows the generic label.
    final name = safeDisplayName(user?.displayName,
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
                        if (signedIn) ...[
                          const SizedBox(width: 6),
                          VerifiedBadge(l10n),
                        ],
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
                          onLanguageChanged: onLanguageChanged)),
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
                          onLanguageChanged: onLanguageChanged)),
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

  /// Application status, derived from the role. A rejected
  /// application leaves the role as 'user' (per the schema), so a
  /// past rejection cannot be told apart from never applying —
  /// that case shows the plain user state.
  Widget _statusCard(BuildContext context, AuthService auth) {
    final l10n = LanguageScope.l10nOf(context, this.l10n);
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
    final l10n = LanguageScope.l10nOf(context, this.l10n);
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
    final l10n = LanguageScope.l10nOf(context, this.l10n);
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
      (
        Icons.privacy_tip_outlined,
        l10n('privacyPolicy'),
        () => _openScreen(
            context,
            PrivacyScreen(
                l10n: l10n,
                myanmar: l10n.my,
                onLanguageChanged: onLanguageChanged)),
      ),
      (
        Icons.description_outlined,
        l10n('termsOfUse'),
        () => _openScreen(
            context,
            TermsScreen(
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
    final l10n = LanguageScope.l10nOf(context, this.l10n);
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
    final l10n = LanguageScope.l10nOf(context, this.l10n);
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
  const ProfileStats({
    this.boughtMmk = 0,
    this.soldMmk = 0,
    this.tradedMmk = 0,
    this.feesMmk = 0,
    this.completedCount = 0,
    this.openCount = 0,
    this.asBuyerMmk = 0,
    this.asBuyerCount = 0,
  });
}

ProfileStats computeProfileStats(
    List<Order> orders, String uid, String role) {
  final completed = orders.where((o) => o.status == 'completed');
  final open = orders.where((o) => !isFinalOrder(o)).length;
  int sum(Iterable<Order> os) =>
      os.fold(0, (a, o) => a + o.exchangeMmk);
  if (role == 'admin') {
    return ProfileStats(
      tradedMmk: sum(completed),
      feesMmk: completed.fold(0, (a, o) => a + o.feeMmk),
      completedCount: completed.length,
      openCount: open,
    );
  }
  final asAgent =
      completed.where((o) => o.resolvedAgentId == uid).toList();
  final asBuyer = completed.where((o) => o.buyerId == uid).toList();
  if (role == 'agent') {
    return ProfileStats(
      tradedMmk: sum(asAgent),
      completedCount: asAgent.length,
      openCount: open,
      asBuyerMmk: sum(asBuyer),
      asBuyerCount: asBuyer.length,
    );
  }
  // User / agent-pending: bought = money buy + account buy;
  // sold = money sell + account sales as seller.
  final bought = asBuyer.where((o) => o.direction == 'buy');
  final sold = [
    ...asBuyer.where((o) => o.direction != 'buy' && !o.isAccount),
    ...asAgent.where((o) => o.isAccount),
  ];
  final mine = {...asBuyer.map((o) => o.id), ...sold.map((o) => o.id)};
  return ProfileStats(
    boughtMmk: sum(bought),
    soldMmk: sum(sold),
    completedCount: mine.length,
    openCount: open,
  );
}

/// Stats card + recent completed history, fed by the same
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

  Widget _statsAndHistory(BuildContext context, List<Order> orders,
      String uid, String role) {
    final stats = computeProfileStats(orders, uid, role);
    // Dedupe by id (merged streams / legacy docs can repeat an
    // order; duplicate keys in the history Column throw and
    // grey the tab in release).
    final seen = <String>{};
    final recent = orders
        .where((o) => o.status == 'completed')
        .where((o) => o.id.isEmpty || seen.add(o.id))
        .take(5)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(l10n('tradingStats')),
        _statsCard(role, stats),
        SectionTitle(l10n('orderHistory'),
            action: l10n('seeAll'),
            onAction: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => OrderHistoryScreen(
                      l10n: l10n,
                      myanmar: l10n.my,
                      onLanguageChanged:
                          widget.onLanguageChanged,
                      streamFactory: _factory!,
                    ),
                  ),
                )),
        if (recent.isEmpty)
          Padding(
            padding:
                const EdgeInsets.symmetric(horizontal: 16),
            child: Text(l10n('noHistoryOrders'),
                style: const TextStyle(
                    fontSize: 12.5,
                    color: TpColors.muted,
                    height: kMyLineHeight)),
          )
        else
          Padding(
            padding:
                const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
                children: [
                  for (var i = 0; i < recent.length; i++)
                    _safeRow(context, recent[i], i),
                ]),
          ),
      ],
    );
  }

  Widget _statsCard(String role, ProfileStats s) {
    String mmk(int v) => '${formatMmk(v)} MMK';
    final tiles = <(String, String)>[
      if (role == 'admin') ...[
        (l10n('platformVolume'), mmk(s.tradedMmk)),
        (l10n('feesCollected'), mmk(s.feesMmk)),
      ] else if (role == 'agent') ...[
        (l10n('totalTraded'), mmk(s.tradedMmk)),
        if (s.asBuyerCount > 0)
          (l10n('asBuyer'), '${mmk(s.asBuyerMmk)} (${s.asBuyerCount})'),
      ] else ...[
        (l10n('totalBought'), mmk(s.boughtMmk)),
        (l10n('totalSold'), mmk(s.soldMmk)),
      ],
      (l10n('completedOrdersCount'), '${s.completedCount}'),
      (l10n('openOrdersCount'), '${s.openCount}'),
    ];
    return Card(
      key: const ValueKey('profileStatsCard'),
      margin: const EdgeInsets.symmetric(horizontal: 16),
      elevation: 0,
      color: TpColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: TpColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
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
                            style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: TpColors.blue,
                                height: kMyLineHeight)),
                      ],
                    ),
                  ))
              .toList(),
        ),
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
