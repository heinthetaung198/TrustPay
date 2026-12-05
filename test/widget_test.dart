import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:trustpay/main.dart';

void main() {
  testWidgets('TrustPay app loads with Home, Marketplace, Orders, Profile',
      (tester) async {
    // Tall viewport so the lazy ListViews build all children at once.
    tester.view.physicalSize = const Size(400, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const TrustPayApp());
    await tester.pumpAndSettle();

    // Brand + home content.
    expect(find.text('TrustPay'), findsWidgets);
    expect(find.text('Shwe Mandalay Mobile'), findsOneWidget);
    expect(find.text('Aung Trade Hub'), findsOneWidget);

    // Bottom nav labels.
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Marketplace'), findsOneWidget);
    expect(find.text('Orders'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);

    // Switch to Orders tab (Chat & Escrow).
    await tester.tap(find.text('Orders'));
    await tester.pumpAndSettle();
    expect(find.text('Pay to Escrow'), findsOneWidget);
    expect(find.text('454,500 MMK'), findsWidgets);
  });
}
