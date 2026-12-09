import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'data.dart';
import 'firebase_options.dart';
import 'l10n.dart';
import 'language_storage.dart';
import 'notification_banner.dart';
import 'rates_store.dart';
import 'screens/escrow_screen.dart';
import 'screens/home_screen.dart';
import 'screens/marketplace_screen.dart';
import 'screens/notifications_screen.dart';
import 'screens/profile_screen.dart';
import 'services/applications_service.dart';
import 'services/auth_service.dart';
import 'services/chat_service.dart';
import 'services/fcm_service.dart';
import 'services/listings_store.dart';
import 'services/orders_service.dart';
import 'tp_app_bar.dart';
import 'widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Firebase initialisation (real config in firebase_options.dart,
  // project monaddailynews). If init fails (offline / wrong
  // config), every Firestore/Auth call fails at runtime
  // afterwards. The services catch those failures and degrade
  // (empty listings, sign-in error state) instead of crashing —
  // so a failed init must never stop the app from starting.
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    debugPrint('TrustPay: Firebase.initializeApp failed (degraded mode): $e');
  }
  // Restore the saved language (English / Myanmar) BEFORE the
  // first frame, so a reload restores Myanmar instead of
  // resetting to English. localStorage reads synchronously on
  // web, so the first frame already has the right language.
  final languageStorage = createLanguageStorage();
  final savedMyanmar = languageStorage.loadMyanmar() ?? false;
  runApp(TrustPayApp(
    initialMyanmar: savedMyanmar,
    languageStorage: languageStorage,
  ));
}

/// TrustPay — P2P escrow marketplace.
///
/// One Flutter codebase: Web PWA now, Android / iOS later with no rewrite.
/// Language: English / Myanmar toggle in the header.
/// No demo data: the Marketplace starts empty until an agent posts
/// a listing; rates are the live street rates (see RatesStore).
/// Backend (Phase 1): shared listings, shared escrow chat, agent
/// applications and push-token plumbing over Firestore — see
/// backend-schema.md. The services are owned by the State (not
/// created inside the provider tree) so [_openEscrow] can use them
/// directly; the providers expose those same instances to the
/// screens. The UI worker's screens look the services up with
/// nullable watches, which resolve against these registrations.
class TrustPayApp extends StatefulWidget {
  /// Language the app starts in (restored from storage by main()).
  final bool initialMyanmar;

  /// Storage for the language choice; main() passes the real
  /// one, tests may pass a fake. Defaults to the platform
  /// storage when omitted.
  final LanguageStorage? languageStorage;

  const TrustPayApp({
    super.key,
    this.initialMyanmar = false,
    this.languageStorage,
  });

  @override
  State<TrustPayApp> createState() => _TrustPayAppState();
}

class _TrustPayAppState extends State<TrustPayApp> {
  late final AuthService _authService = AuthService();
  late final ListingsStore _listingsStore =
      ListingsStore(authService: _authService);
  late final OrdersService _ordersService =
      OrdersService(authService: _authService);
  late final ChatService _chatService = ChatService();
  late final ApplicationsService _applicationsService =
      ApplicationsService(authService: _authService);
  late final FcmService _fcmService = FcmService(auth: _authService);

  int _index = 0;
  late bool _myanmar = widget.initialMyanmar;
  late final LanguageStorage _languageStorage =
      widget.languageStorage ?? createLanguageStorage();
  Order? _activeOrder;
  String? _activeOrderId;
  // Bumps on every order landing: the EscrowScreen gets a fresh
  // key, so a new order always starts a fresh chat screen
  // (messages at the latest, input visible) — even when the new
  // order has identical content to the previous one, which
  // didUpdateWidget alone could not detect. Tapping the Orders
  // tab does not bump it, so the scroll position is kept across
  // tab switches.
  int _escrowNonce = 0;
  // Foreground-notification banner (see _onForegroundMessage):
  // the message being shown, with its resolved title/body.
  RemoteMessage? _bannerMessage;
  String _bannerTitle = '';
  String _bannerBody = '';
  Timer? _bannerTimer;

  L10n get l10n => L10n(_myanmar);

  /// Language switch (AppBar toggle + Settings screen share it):
  /// save the choice and rebuild with the new L10n.
  void _setLanguage(bool next) {
    _languageStorage.saveMyanmar(next);
    setState(() => _myanmar = next);
  }

  @override
  void initState() {
    super.initState();
    // Foreground push: the service worker does not fire while the
    // app is open, so a foreground message arrives on
    // FcmService.lastMessage (set by FirebaseMessaging.onMessage)
    // and would otherwise be silently swallowed — nothing on
    // screen listened to it before the banner. Show it on any tab.
    _fcmService.lastMessage.addListener(_onForegroundMessage);
  }

  @override
  void dispose() {
    _fcmService.lastMessage.removeListener(_onForegroundMessage);
    _bannerTimer?.cancel();
    _authService.dispose();
    _listingsStore.dispose();
    _fcmService.dispose();
    super.dispose();
  }

  /// A foreground FCM message arrived (FcmService.lastMessage was
  /// set by FirebaseMessaging.onMessage): show it as a banner.
  /// Messages with no title and no body to show are skipped. A
  /// new message replaces the current banner and restarts the
  /// auto-dismiss timer.
  void _onForegroundMessage() {
    final msg = _fcmService.lastMessage.value;
    if (msg == null) return;
    final title = msg.notification?.title ??
        (msg.data['title'] as String?) ??
        'TrustPay';
    final body =
        msg.notification?.body ?? (msg.data['body'] as String?) ?? '';
    if (title == 'TrustPay' && body.isEmpty) return;
    _bannerTimer?.cancel();
    setState(() {
      _bannerMessage = msg;
      _bannerTitle = title;
      _bannerBody = body;
    });
    _bannerTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _bannerMessage = null);
    });
  }

  void _dismissBanner() {
    _bannerTimer?.cancel();
    if (_bannerMessage != null) setState(() => _bannerMessage = null);
  }

  /// Banner tap: navigate when the message carries a valid
  /// in-app data.url (e.g. '/#/escrow' → Orders tab), otherwise
  /// just dismiss.
  void _onBannerTap() {
    final msg = _bannerMessage;
    if (msg == null) return;
    final tab = tabIndexForNotificationUrl(msg.data['url'] as String?);
    _dismissBanner();
    if (tab != null && tab != _index) setState(() => _index = tab);
  }

  /// Marketplace order-card confirm: land in the escrow chat
  /// IMMEDIATELY with the local order, then persist the order in
  /// Firestore in the background (status 'pending_payment') and
  /// attach the returned id when it lands. The old code awaited
  /// the Firestore write before switching tabs, so on a real phone
  /// the user sat on the Marketplace with no feedback for the
  /// network round-trip instead of landing straight in the chat.
  /// Degraded mode (Firebase unavailable / offline / signed out):
  /// the write fails or is skipped and the chat stays local-only.
  void _openEscrow(Order order) {
    setState(() {
      _activeOrder = order;
      _activeOrderId = null;
      _escrowNonce++;
      _index = 2; // Orders tab = Chat & Escrow.
    });
    unawaited(_persistOrder(order));
  }

  Future<void> _persistOrder(Order order) async {
    try {
      final buyerId = _authService.currentUser?.uid;
      if (buyerId == null) return;
      final withBuyer = order.copyWith(
        buyerId: buyerId,
        agentId: order.resolvedAgentId,
      );
      final orderId = await _ordersService.createOrder(withBuyer);
      if (!mounted) return;
      setState(() {
        _activeOrder = withBuyer.copyWith(id: orderId);
        _activeOrderId = orderId;
      });
    } catch (e) {
      debugPrint('TrustPay: createOrder failed, staying on local escrow: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      HomeScreen(l10n: l10n),
      MarketplaceScreen(
        l10n: l10n,
        onOpenEscrow: _openEscrow,
        myanmar: _myanmar,
        onLanguageChanged: _setLanguage,
      ),
      EscrowScreen(
          key: ValueKey('escrow-$_escrowNonce'),
          l10n: l10n,
          order: _activeOrder,
          orderId: _activeOrderId),
      ProfileScreen(
        l10n: l10n,
        onOpenOrders: () => setState(() => _index = 2),
        onLanguageChanged: _setLanguage,
      ),
    ];
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthService>.value(value: _authService),
        ChangeNotifierProvider<ListingsStore>.value(value: _listingsStore),
        ChangeNotifierProvider<FcmService>.value(value: _fcmService),
        Provider<OrdersService>.value(value: _ordersService),
        Provider<ChatService>.value(value: _chatService),
        Provider<ApplicationsService>.value(value: _applicationsService),
        ChangeNotifierProvider(create: (_) => RatesStore()),
      ],
      child: MaterialApp(
        title: 'TrustPay',
        debugShowCheckedModeBanner: false,
        theme: TpTheme.light(),
        // The bell in TpAppBar navigates here by name, so the
        // AppBar never imports the Notifications screen (no
        // import cycle). The route is built with the current
        // language and services.
        onGenerateRoute: (settings) {
          if (settings.name == '/notifications') {
            return MaterialPageRoute(
              builder: (_) => NotificationsScreen(
                l10n: l10n,
                fcm: _fcmService,
                myanmar: _myanmar,
                onLanguageChanged: _setLanguage,
              ),
            );
          }
          return null;
        },
        // Banner overlays the whole screen (AppBar included):
        // it lives in this outer Stack, not the body Stack, so
        // it sits at the very top over the logo — Gary's call.
        home: Stack(
          children: [
            Scaffold(
        // The shared top bar (TrustPay + language + bell): the
        // same TpAppBar every pushed screen uses, so the bar
        // never disappears when a sub-screen opens.
        appBar: TpAppBar(
          l10n: l10n,
          myanmar: _myanmar,
          onLanguageChanged: _setLanguage,
          showBack: false,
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
            // Foreground-notification banner: overlays the very
            // top of the screen (AppBar/logo included), so a push
            // is seen even with the app open. Only present while
            // a message is being shown, so the layout is
            // unchanged otherwise.
            if (_bannerMessage != null)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: ForegroundNotificationBanner(
                        key: ValueKey(_bannerMessage),
                        title: _bannerTitle,
                        body: _bannerBody,
                        onTap: _onBannerTap,
                        onDismiss: _dismissBanner,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
