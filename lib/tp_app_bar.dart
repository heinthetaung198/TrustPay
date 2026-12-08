import 'package:flutter/material.dart';

import 'l10n.dart';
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
/// Language toggle on a pushed screen also pops the route: a
/// pushed route keeps the L10n it was built with, so it would
/// not rebuild in the new language otherwise (same reason the
/// Settings language tiles pop after switching).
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
            onPressed: () => _onLanguageToggle(context),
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
              myanmar ? 'မြန်မာ' : 'EN',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: TpColors.blue,
                height: kMyLineHeight,
              ),
            ),
          ),
        ),
        if (showBell)
          IconButton(
            icon: const Icon(Icons.notifications_outlined, size: 22),
            onPressed: () =>
                Navigator.of(context).pushNamed('/notifications'),
          ),
      ],
    );
  }

  void _onLanguageToggle(BuildContext context) {
    onLanguageChanged(!myanmar);
    if (showBack) Navigator.of(context).maybePop();
  }
}
