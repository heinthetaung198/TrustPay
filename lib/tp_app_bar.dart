import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'l10n.dart';
import 'language_scope.dart';
import 'services/fcm_service.dart';
import 'widgets.dart';

/// The app's top bar — TrustPay logo + title, language toggle,
/// bell — shared by the tab root and every pushed screen, so the
/// bar never disappears when a sub-screen opens (Gary's 2026-12-08
/// report: entering a Profile tab made the bar vanish).
///
/// Pushed screens show the standard blue back arrow (leading)
/// that pops the route; the tab root shows none. The bell is
/// hidden on the Notifications screen itself (it would push a
/// duplicate). The bell navigates via the '/notifications' named
/// route (registered in main.dart) so this file never imports
/// the Notifications screen — no import cycle.
///
/// Language toggle NEVER pops (Gary 2026-12-19: switching
/// inside the escrow chat kicked him out). LanguageScope
/// rebuilds pushed screens in place, route/state preserved.
class TpAppBar extends StatelessWidget implements PreferredSizeWidget {
  final L10n l10n;
  final bool myanmar;
  final ValueChanged<bool> onLanguageChanged;
  final bool showBack;
  final bool showBell;

  const TpAppBar({
    required this.l10n,
    required this.myanmar,
    required this.onLanguageChanged,
    this.showBack = true,
    this.showBell = true,
    super.key,
  });

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final liveMyanmar =
        LanguageScope.maybeOf(context)?.myanmar ?? myanmar;
    return AppBar(
      automaticallyImplyLeading: false,
      leading: showBack ? const BackButton(color: TpColors.blue) : null,
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: TpColors.blue,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(Icons.shield, size: 16, color: Colors.white),
          ),
          const SizedBox(width: 8),
          const Text('TrustPay'),
        ],
      ),
      actions: [
        // English / Myanmar toggle — compact single button.
        // The choice is saved, so a reload restores it.
        Padding(
          padding: const EdgeInsets.only(right: 4),
          child: TextButton(
            onPressed: () => onLanguageChanged(!liveMyanmar),
            style: TextButton.styleFrom(
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              // Genuinely tall box for Myanmar stacked glyphs:
              // at 12px the "မြန်မာ" ink spans ~19px in Noto and
              // more in system fonts, and the pill's rounded
              // corners leave almost no flat edge at the ends, so
              // the previous 28px pill let the marks poke out
              // above/below. 40px keeps them inside with room.
              minimumSize: const Size(0, 40),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              backgroundColor: TpColors.blueLight,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: Text(
              liveMyanmar ? 'မြန်မာ' : 'EN',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: TpColors.blue,
                height: kMyLineHeight,
              ),
            ),
          ),
        ),
        if (showBell) _bellButton(context),
      ],
    );
  }

  /// Bell with the red unread-count badge (foreground
  /// notifications this session; cleared when the list opens).
  /// The FcmService lookup is guarded: some tests/pushed
  /// screens build this bar without the provider, and a
  /// missing badge must never crash the bar.
  Widget _bellButton(BuildContext context) {
    FcmService? fcm;
    try {
      fcm = Provider.of<FcmService?>(context, listen: false);
    } catch (_) {
      fcm = null;
    }
    Widget icon(int count) => TpBadgedIcon(
          icon: Icons.notifications_outlined,
          size: 22,
          count: count,
          badgeKey: const ValueKey('bellBadge'),
        );
    return IconButton(
      icon: fcm == null
          ? icon(0)
          : ValueListenableBuilder<int>(
              valueListenable: fcm.unreadCount,
              builder: (_, count, __) => icon(count),
            ),
      onPressed: () =>
          Navigator.of(context).pushNamed('/notifications'),
    );
  }

}
