import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:trustpay/main.dart';
import 'package:trustpay/notification_banner.dart';
import 'package:trustpay/services/fcm_service.dart';

/// Foreground-notification banner tests.
///
/// The banner listens to FcmService.lastMessage (set by
/// FirebaseMessaging.onMessage while the app is open). In tests
/// there is no Firebase, so the message is injected by setting
/// lastMessage directly — the same ValueNotifier the real
/// onMessage listener writes to. No golden fonts are loaded here:
/// these tests assert text presence / navigation, not pixels
/// (and FontLoader.load() inside a testWidgets body hangs on
/// this VM — see widget_test.dart).
void main() {
  Future<FcmService> pumpApp(WidgetTester tester,
      {void Function()? soundPlayer}) async {
    tester.view.physicalSize = const Size(400, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester
        .pumpWidget(TrustPayApp(notificationSoundPlayer: soundPlayer));
    await tester.pumpAndSettle();
    return Provider.of<FcmService>(
        tester.element(find.byType(MaterialApp)),
        listen: false);
  }

  const testMessage = RemoteMessage(
    notification: RemoteNotification(
      title: 'Order update',
      body: 'Your payment was confirmed',
    ),
    data: {'url': '/#/escrow'},
  );

  void showTestMessage(FcmService fcm) {
    fcm.lastMessage.value = testMessage;
  }

  int currentTab(WidgetTester tester) =>
      tester
          .widget<BottomNavigationBar>(
              find.byType(BottomNavigationBar))
          .currentIndex;

  testWidgets('foreground message shows a banner with title and body',
      (tester) async {
    final fcm = await pumpApp(tester);
    expect(find.text('Order update'), findsNothing);
    showTestMessage(fcm);
    await tester.pump();
    expect(find.text('Order update'), findsOneWidget);
    expect(find.text('Your payment was confirmed'), findsOneWidget);
    expect(find.byType(ForegroundNotificationBanner), findsOneWidget);
  });

  testWidgets('close button dismisses the banner', (tester) async {
    final fcm = await pumpApp(tester);
    showTestMessage(fcm);
    await tester.pump();
    expect(find.text('Order update'), findsOneWidget);
    await tester.tap(find.descendant(
      of: find.byType(ForegroundNotificationBanner),
      matching: find.byIcon(Icons.close),
    ));
    await tester.pump();
    expect(find.text('Order update'), findsNothing);
    expect(find.byType(ForegroundNotificationBanner), findsNothing);
  });

  testWidgets('swiping the banner up dismisses it', (tester) async {
    final fcm = await pumpApp(tester);
    showTestMessage(fcm);
    await tester.pump();
    expect(find.byType(ForegroundNotificationBanner), findsOneWidget);
    await tester.drag(find.byType(ForegroundNotificationBanner),
        const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.byType(ForegroundNotificationBanner), findsNothing);
  });

  testWidgets('tapping the banner navigates to the escrow tab',
      (tester) async {
    final fcm = await pumpApp(tester);
    expect(currentTab(tester), 0); // Home tab.
    showTestMessage(fcm);
    await tester.pump();
    await tester.tap(find.text('Order update'));
    await tester.pump();
    expect(find.byType(ForegroundNotificationBanner), findsNothing);
    expect(currentTab(tester), 2); // Orders tab = Chat & Escrow.
  });

  testWidgets('tapping a banner with an unknown url just dismisses',
      (tester) async {
    final fcm = await pumpApp(tester);
    fcm.lastMessage.value = const RemoteMessage(
      notification: RemoteNotification(
        title: 'Hello',
        body: 'External link',
      ),
      data: {'url': 'https://example.com/somewhere'},
    );
    await tester.pump();
    expect(find.text('Hello'), findsOneWidget);
    await tester.tap(find.text('Hello'));
    await tester.pump();
    expect(find.byType(ForegroundNotificationBanner), findsNothing);
    expect(currentTab(tester), 0); // Stayed on Home.
  });

  testWidgets('banner auto-dismisses after a few seconds',
      (tester) async {
    final fcm = await pumpApp(tester);
    showTestMessage(fcm);
    await tester.pump();
    expect(find.byType(ForegroundNotificationBanner), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
    expect(find.byType(ForegroundNotificationBanner), findsNothing);
  });

  testWidgets('message with no title or body shows no banner',
      (tester) async {
    final fcm = await pumpApp(tester);
    fcm.lastMessage.value = const RemoteMessage(data: {});
    await tester.pump();
    expect(find.byType(ForegroundNotificationBanner), findsNothing);
  });

  test('tabIndexForNotificationUrl maps known routes', () {
    expect(tabIndexForNotificationUrl('/#/escrow'), 2);
    expect(tabIndexForNotificationUrl('/#/orders'), 2);
    expect(tabIndexForNotificationUrl('/#/marketplace'), 1);
    expect(tabIndexForNotificationUrl('/#/support'), 3);
    expect(tabIndexForNotificationUrl('/#/profile'), 3);
    expect(tabIndexForNotificationUrl('/#/agent'), 3);
    expect(tabIndexForNotificationUrl('/#/dashboard'), 3);
    expect(tabIndexForNotificationUrl('/'), 0);
    expect(tabIndexForNotificationUrl('/#/home'), 0);
    expect(tabIndexForNotificationUrl(null), isNull);
    expect(tabIndexForNotificationUrl(''), isNull);
    expect(tabIndexForNotificationUrl('https://example.com/x'), isNull);
    expect(tabIndexForNotificationUrl('/#/unknown'), isNull);
  });

  testWidgets('data-only foreground message banners and chimes',
      (tester) async {
    var plays = 0;
    final fcm = await pumpApp(tester, soundPlayer: () => plays++);
    // Real sender shape since 2026-12-16: no notification
    // payload, title/body/url in data only.
    fcm.lastMessage.value = const RemoteMessage(data: {
      'title': 'TrustPay — စာအသစ် / New message',
      'body': 'heinlay lay06: Test noti sound',
      'url': '/#/escrow?orderId=order42',
      'orderId': 'order42',
      'type': 'new_message',
      'tag': 'trustpay-new_message-order42',
    });
    await tester.pump();
    expect(find.byType(ForegroundNotificationBanner), findsOneWidget);
    expect(find.text('heinlay lay06: Test noti sound'), findsOneWidget);
    expect(plays, 1);
  });

  testWidgets('foreground message plays the chime once; empty does not',
      (tester) async {
    var plays = 0;
    final fcm = await pumpApp(tester, soundPlayer: () => plays++);
    // Empty message: no banner, no sound.
    fcm.lastMessage.value = const RemoteMessage(data: {});
    await tester.pump();
    expect(plays, 0);
    // Real message: banner + exactly one chime.
    showTestMessage(fcm);
    await tester.pump();
    expect(find.byType(ForegroundNotificationBanner), findsOneWidget);
    expect(plays, 1);
  });
}
