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

  /// Marketplace order-card confirm: persist the order in
  /// Firestore first (status 'pending_payment'), then open the
  /// escrow chat with the returned order id. Degraded mode
  /// (Firebase unavailable / offline / signed out): the Firestore
  /// write fails and the escrow screen opens with the local order
  /// and no order id instead — the chat then stays local-only.
  Future<void> _openEscrow(Order order) async {
    Order orderToShow = order;
    String? orderId;
    try {
      final buyerId = _authService.currentUser?.uid;
      if (buyerId != null) {
        final withBuyer = order.copyWith(
          buyerId: buyerId,
          agentId: order.resolvedAgentId,
        );
        orderId = await _ordersService.createOrder(withBuyer);
        orderToShow = withBuyer.copyWith(id: orderId);
      }
    } catch (e) {
      debugPrint('TrustPay: createOrder failed, opening local escrow: $e');
    }
    if (!mounted) return;
    setState(() {
      _activeOrder = orderToShow;
      _activeOrderId = orderId;
      _index = 2; // Orders tab = Chat & Escrow.
    });
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      HomeScreen(l10n: l10n),
      MarketplaceScreen(l10n: l10n, onOpenEscrow: _openEscrow),
      EscrowScreen(l10n: l10n, order: _activeOrder, orderId: _activeOrderId),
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
        // Banner overlays the whole screen (AppBar included):
        // it lives in this outer Stack, not the body Stack, so
        // it sits at the very top over the logo — Gary's call.
        home: Stack(
          children: [
            Scaffold(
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
            // The choice is saved, so a reload restores it.
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: TextButton(
                onPressed: () => _setLanguage(!_myanmar),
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
            // Bell opens the notifications list: the foreground
            // messages received this session, newest first
            // (FcmService.messageHistory). It used to do nothing
            // (onPressed: () {}) — a dead button on every screen.
            // Builder: the AppBar is built from the State's
            // context (above MaterialApp), so Navigator.of needs
            // a context from below the Navigator.
            Builder(
              builder: (innerContext) => IconButton(
                icon: const Icon(Icons.notifications_outlined, size: 22),
                onPressed: () => Navigator.of(innerContext).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        NotificationsScreen(l10n: l10n, fcm: _fcmService),
                  ),
                ),
              ),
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
