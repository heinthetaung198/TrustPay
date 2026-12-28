import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n.dart';
import '../language_scope.dart';
import '../services/auth_service.dart';
import '../services/boost_chat_service.dart';
import '../tp_app_bar.dart';
import '../widgets.dart';
import 'boost_chat_screen.dart';

/// Boost: what paid merchant promotion is, and how to get it.
///
/// Deliberately no price: Boost pricing is set by Admin and
/// there is no fixed price in the app. The gold button opens
/// the Boost Admin chat (Gary 2026-12-28) — one persistent
/// thread per signed-in user; Admin sees every thread in
/// Admin Panel → Boost chats. Signed-out users get a sign-in
/// prompt instead of a dead button.
class BoostScreen extends StatelessWidget {
  final L10n l10n;

  /// Current language (true = Myanmar) — the shared AppBar's
  /// toggle needs it, and the toggle calls this back.
  final bool myanmar;
  final ValueChanged<bool> onLanguageChanged;

  const BoostScreen({
    required this.l10n,
    required this.myanmar,
    required this.onLanguageChanged,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = LanguageScope.l10nOf(context, this.l10n);
    final myanmar = l10n.my;
    final auth = context.watch<AuthService?>();
    final signedIn = auth != null && auth.isSignedIn && auth.uid != null;
    return Scaffold(
      // The shared top bar stays visible (TrustPay + language +
      // bell, blue back arrow) — the old title-only AppBar made
      // the bar disappear when this screen opened. The screen's
      // own title is the header below.
      appBar: TpAppBar(
        l10n: l10n,
        myanmar: myanmar,
        onLanguageChanged: onLanguageChanged,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            children: [
              TpScreenHeader(
                icon: Icons.rocket_launch,
                title: l10n('boostListing'),
                iconBackground: TpColors.goldLight,
                iconColor: TpColors.gold,
              ),
              const SizedBox(height: 6),
              InfoCard(
                title: l10n('whatIsBoost'),
                body: l10n('whatIsBoostBody'),
                icon: Icons.rocket_launch,
              ),
              InfoCard(
                title: l10n('boostPriceTitle'),
                body: l10n('boostPriceBody'),
                icon: Icons.payments_outlined,
              ),
              InfoCard(
                title: l10n('boostNextStep'),
                body: l10n('boostNextStepBody'),
                icon: Icons.chat_outlined,
                highlight: TpColors.goldLight,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: signedIn
                    ? _chatButton(context, l10n, auth)
                    : _signInPrompt(context, l10n, auth),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  /// Gold chat button with the unread badge for this side:
  /// the user's own unread count, or Admin's total across
  /// every Boost thread.
  Widget _chatButton(BuildContext context, L10n l10n, AuthService auth) {
    final service =
        context.watch<BoostChatService?>() ?? FirestoreBoostChatService();
    final Stream<int> unread = auth.isAdmin
        ? service.watchAllThreads().map(
            (threads) =>
                threads.fold<int>(0, (sum, t) => sum + t.adminUnreadCount),
          )
        : service
              .watchThread(auth.uid!)
              .map((thread) => thread?.userUnreadCount ?? 0);
    return StreamBuilder<int>(
      stream: unread,
      builder: (context, snapshot) {
        final count = snapshot.data ?? 0;
        return SizedBox(
          height: 48,
          child: FilledButton.icon(
            key: const ValueKey('boostChatButton'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => auth.isAdmin
                    ? BoostChatListScreen(
                        l10n: l10n,
                        myanmar: l10n.my,
                        onLanguageChanged: onLanguageChanged,
                      )
                    : BoostChatScreen(
                        l10n: l10n,
                        myanmar: l10n.my,
                        onLanguageChanged: onLanguageChanged,
                      ),
              ),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: TpColors.gold,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(Icons.chat_bubble_outline, size: 19),
            label: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    auth.isAdmin ? l10n('boostChats') : l10n('boostChatButton'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      height: kMyLineHeight,
                    ),
                  ),
                ),
                if (count > 0) ...[
                  const SizedBox(width: 8),
                  TpCountBadge(
                    key: const ValueKey('boostChatUnreadBadge'),
                    count: count,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _signInPrompt(BuildContext context, L10n l10n, AuthService? auth) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n('signInToBoostChat'),
          key: const ValueKey('boostChatSignInPrompt'),
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 13,
            color: TpColors.muted,
            height: kMyLineHeight,
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 44,
          child: GoogleSignInButton(
            key: const ValueKey('boostSignInButton'),
            label: l10n('signInWithGoogle'),
            onPressed: auth == null
                ? () => ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(l10n('servicesUnavailable'))),
                  )
                : () async {
                    try {
                      await auth.signInWithGoogle();
                    } catch (_) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(l10n('somethingWentWrong'))),
                        );
                      }
                    }
                  },
          ),
        ),
      ],
    );
  }
}
