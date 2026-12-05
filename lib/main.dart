import 'package:flutter/material.dart';

import 'data.dart';
import 'l10n.dart';
import 'screens/escrow_screen.dart';
import 'screens/home_screen.dart';
import 'screens/marketplace_screen.dart';
import 'screens/profile_screen.dart';
import 'widgets.dart';

void main() {
  runApp(const TrustPayApp());
}

/// TrustPay — P2P escrow marketplace (demo build, mock data only).
///
/// One Flutter codebase: Web PWA now, Android / iOS later with no rewrite.
/// Language: English / Myanmar toggle in the header.
class TrustPayApp extends StatefulWidget {
  const TrustPayApp({super.key});

  @override
  State<TrustPayApp> createState() => _TrustPayAppState();
}

class _TrustPayAppState extends State<TrustPayApp> {
  int _index = 0;
  bool _myanmar = false;
  Merchant _merchant = koAung;

  L10n get l10n => L10n(_myanmar);

  void _openEscrow(Merchant merchant) {
    setState(() {
      _merchant = merchant;
      _index = 2; // Orders tab = Chat & Escrow.
    });
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      HomeScreen(l10n: l10n, onOpenEscrow: _openEscrow),
      MarketplaceScreen(l10n: l10n, onOpenEscrow: _openEscrow),
      EscrowScreen(l10n: l10n, merchant: _merchant),
      ProfileScreen(l10n: l10n),
    ];
    return MaterialApp(
      title: 'TrustPay',
      debugShowCheckedModeBanner: false,
      theme: TpTheme.light(),
      home: Scaffold(
        appBar: AppBar(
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
                child: const Icon(Icons.shield,
                    size: 16, color: Colors.white),
              ),
              const SizedBox(width: 8),
              const Text('TrustPay'),
            ],
          ),
          actions: [
            // English / Myanmar toggle — compact single button.
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: TextButton(
                onPressed: () => setState(() => _myanmar = !_myanmar),
                style: TextButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  minimumSize: const Size(0, 0),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: TpColors.blueLight,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: Text(
                  _myanmar ? 'မြန်မာ' : 'EN',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: TpColors.blue,
                  ),
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.notifications_outlined, size: 22),
              onPressed: () {},
            ),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: IndexedStack(index: _index, children: screens),
          ),
        ),
        bottomNavigationBar: BottomNavigationBar(
          currentIndex: _index,
          onTap: (i) => setState(() => _index = i),
          type: BottomNavigationBarType.fixed,
          selectedItemColor: TpColors.blue,
          unselectedItemColor: TpColors.muted,
          selectedFontSize: 11,
          unselectedFontSize: 11,
          items: [
            BottomNavigationBarItem(
                icon: const Icon(Icons.home_outlined),
                activeIcon: const Icon(Icons.home),
                label: l10n('home')),
            BottomNavigationBarItem(
                icon: const Icon(Icons.storefront_outlined),
                activeIcon: const Icon(Icons.storefront),
                label: l10n('marketplace')),
            BottomNavigationBarItem(
                icon: const Icon(Icons.receipt_long_outlined),
                activeIcon: const Icon(Icons.receipt_long),
                label: l10n('orders')),
            BottomNavigationBarItem(
                icon: const Icon(Icons.person_outline),
                activeIcon: const Icon(Icons.person),
                label: l10n('profile')),
          ],
        ),
      ),
    );
  }
}
