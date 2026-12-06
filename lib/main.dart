import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'data.dart';
import 'l10n.dart';
import 'listings_store.dart';
import 'rates_store.dart';
import 'screens/escrow_screen.dart';
import 'screens/home_screen.dart';
import 'screens/marketplace_screen.dart';
import 'screens/profile_screen.dart';
import 'widgets.dart';

void main() {
  runApp(const TrustPayApp());
}

/// TrustPay — P2P escrow marketplace.
///
/// One Flutter codebase: Web PWA now, Android / iOS later with no rewrite.
/// Language: English / Myanmar toggle in the header.
/// No demo data: the Marketplace starts empty until an agent posts
/// a listing; rates are the live street rates (see RatesStore).
class TrustPayApp extends StatefulWidget {
  const TrustPayApp({super.key});

  @override
  State<TrustPayApp> createState() => _TrustPayAppState();
}

class _TrustPayAppState extends State<TrustPayApp> {
  int _index = 0;
  bool _myanmar = false;
  Order? _activeOrder;

  L10n get l10n => L10n(_myanmar);

  void _openEscrow(Order order) {
    setState(() {
      _activeOrder = order;
      _index = 2; // Orders tab = Chat & Escrow.
    });
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      HomeScreen(l10n: l10n),
      MarketplaceScreen(l10n: l10n, onOpenEscrow: _openEscrow),
      EscrowScreen(l10n: l10n, order: _activeOrder),
      ProfileScreen(l10n: l10n),
    ];
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ListingsStore()),
        ChangeNotifierProvider(create: (_) => RatesStore()),
      ],
      child: MaterialApp(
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
                  _myanmar ? 'မြန်မာ' : 'EN',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: TpColors.blue,
                    height: kMyLineHeight,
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
          selectedLabelStyle:
              const TextStyle(height: kMyLineHeight),
          unselectedLabelStyle:
              const TextStyle(height: kMyLineHeight),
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
      ),
    );
  }
}
