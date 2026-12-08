import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:trustpay/main.dart';
import 'package:trustpay/screens/notifications_screen.dart';
import 'package:trustpay/services/fcm_service.dart';

/// Bell button / notifications screen tests.
///
/// The AppBar bell used to do nothing (onPressed: () {}) — a dead
/// button on every screen. It now opens a list of the foreground
/// push messages received this session (FcmService.messageHistory,
/// newest first), with an empty state until the first message
/// arrives. Messages are injected via FcmService.recordMessage —
/// the same path the real onMessage listener uses. No golden
/// fonts are loaded here: these tests assert text presence and
/// navigation, not pixels (FontLoader.load() inside a testWidgets
/// body hangs on this VM — see widget_test.dart).
void main() {
  Future<FcmService> pumpApp(WidgetTester tester,
      {bool myanmar = false}) async {
    tester.view.physicalSize = const Size(400, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(TrustPayApp(initialMyanmar: myanmar));
    await tester.pumpAndSettle();
    return Provider.of<FcmService>(
        tester.element(find.byType(MaterialApp)),
        listen: false);
  }

  Future<void> tapBell(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.notifications_outlined));
    await tester.pumpAndSettle();
  }

  const firstMessage = RemoteMessage(
    notification: RemoteNotification(
      title: 'Order update',
      body: 'Your payment was confirmed',
    ),
    data: {'url': '/#/orders'},
  );

  const secondMessage = RemoteMessage(
    notification: RemoteNotification(
      title: 'New listing',
      body: 'An agent posted a USD listing',
    ),
    data: {'url': '/#/marketplace'},
  );

  testWidgets('bell opens the notifications screen with empty state',
      (tester) async {
    await pumpApp(tester);
    expect(find.byType(NotificationsScreen), findsNothing);
    await tapBell(tester);
    expect(find.byType(NotificationsScreen), findsOneWidget);
    expect(find.text('Notifications'), findsWidgets);
    expect(find.text('No notifications yet'), findsOneWidget);
    expect(find.text('Notifications you receive will appear here'),
        findsOneWidget);
  });

  testWidgets('received messages appear in the list, newest first',
      (tester) async {
    final fcm = await pumpApp(tester);
    fcm.recordMessage(firstMessage);
    fcm.recordMessage(secondMessage);
    await tapBell(tester);
    expect(find.text('Order update'), findsOneWidget);
    expect(find.text('Your payment was confirmed'), findsOneWidget);
    expect(find.text('New listing'), findsOneWidget);
    expect(find.text('An agent posted a USD listing'), findsOneWidget);
    expect(find.text('No notifications yet'), findsNothing);
    // Newest first: the second message sits above the first.
    final newerTop =
        tester.getTopLeft(find.text('New listing')).dy;
    final olderTop =
        tester.getTopLeft(find.text('Order update')).dy;
    expect(newerTop, lessThan(olderTop));
  });

  testWidgets('back button returns to the previous tab',
      (tester) async {
    await pumpApp(tester);
    await tapBell(tester);
    expect(find.byType(NotificationsScreen), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(NotificationsScreen), findsNothing);
  });

  testWidgets('empty state is shown in Myanmar', (tester) async {
    await pumpApp(tester, myanmar: true);
    await tapBell(tester);
    expect(find.text('အကြောင်းကြားချက်များ'), findsWidgets);
    expect(find.text('အကြောင်းကြားချက် မရှိသေးပါ'), findsOneWidget);
  });
}
