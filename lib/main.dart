import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'app_badge.dart';
import 'data.dart';
import 'firebase_options.dart';
import 'l10n.dart';
import 'language_scope.dart';
import 'language_storage.dart';
import 'notification_banner.dart';
import 'notification_sound.dart';
import 'rates_store.dart';
import 'screens/boost_chat_screen.dart';
import 'screens/escrow_screen.dart';
import 'screens/home_screen.dart';
import 'screens/marketplace_screen.dart';
import 'screens/notifications_screen.dart';
import 'screens/orders_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/help_screen.dart';
import 'services/account_listings_service.dart';
import 'services/admin_queues_service.dart';
import 'services/applications_service.dart';
import 'services/telegram_service.dart';
import 'services/auth_service.dart';
import 'services/boost_chat_service.dart';
import 'services/chat_service.dart';
import 'services/fcm_service.dart';
import 'services/listings_store.dart';
import 'services/orders_service.dart';
import 'services/display_name_service.dart';
import 'services/support_service.dart';
import 'services/verified_service.dart';
import 'services/unread_badges.dart';
import 'unread_storage.dart';
import 'tp_app_bar.dart';
import 'widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  installTpErrorWidget();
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

  /// Test seams: widget tests inject a signed-in fake auth (the
  /// Marketplace order gate requires sign-in) plus fake
  /// orders/chat services, so order landing can be tested
  /// without Firebase. Null in production — the real services
  /// are built by the State.
  final AuthService? authService;
  final OrdersService? ordersService;
  final ChatService? chatService;
  final AccountListingsService? accountListingsService;
  final AdminQueuesService? adminQueuesService;
  final SupportService? supportService;
  final BoostChatService? boostChatService;
  final VerifiedService? verifiedService;
  final DisplayNameService? displayNameService;

  /// Test seam: foreground-notification chime player. Null in
  /// production (real WebAudio chime + vibration); tests
  /// inject a counter so no audio is attempted.
  final void Function()? notificationSoundPlayer;

  /// Test seam: app-icon badge setter. Null in production
  /// (Badging API via setAppBadgeCount); tests record counts.
  final void Function(int count)? appBadgeSetter;

  /// Test seam: unread last-read storage. Null = platform
  /// localStorage; tests inject memory storage.
  final UnreadStorage? unreadStorage;

  const TrustPayApp({
    super.key,
    this.initialMyanmar = false,
    this.languageStorage,
    this.authService,
    this.ordersService,
    this.chatService,
    this.accountListingsService,
    this.adminQueuesService,
    this.supportService,
    this.boostChatService,
    this.verifiedService,
    this.displayNameService,
    this.notificationSoundPlayer,
    this.appBadgeSetter,
    this.unreadStorage,
  });

  @override
  State<TrustPayApp> createState() => _TrustPayAppState();
}

class _TrustPayAppState extends State<TrustPayApp> {
  late final AuthService _authService =
      widget.authService ?? AuthService();
  late final ListingsStore _listingsStore =
      ListingsStore(authService: _authService);
  late final OrdersService _ordersService =
      widget.ordersService ?? OrdersService(authService: _authService);
  late final ChatService _chatService =
      widget.chatService ?? ChatService();
  late final UnreadBadges _unreadBadges = UnreadBadges(
    chat: _chatService,
    storage: widget.unreadStorage,
  );

  // This State sits ABOVE MaterialApp, so Navigator.of /
  // ScaffoldMessenger.of cannot reach the app's navigator or
  // messenger from here — these keys can. The navigator pushes
  // the escrow chat on order confirm; the messenger surfaces a
  // failed order persist (see _persistOrder).
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  late final ApplicationsService _applicationsService =
      ApplicationsService(authService: _authService);
  late final FcmService _fcmService = FcmService(auth: _authService);
  late final TelegramService _telegramService = FirestoreTelegramService();
  late final AccountListingsService _accountListingsService =
      widget.accountListingsService ?? FirestoreAccountListingsService();
  late final AdminQueuesService _adminQueuesService =
      widget.adminQueuesService ?? FirestoreAdminQueuesService();
  late final SupportService _supportService =
      widget.supportService ?? FirestoreSupportService();
  late final BoostChatService _boostChatService =
      widget.boostChatService ?? FirestoreBoostChatService();
  late final VerifiedService _verifiedService =
      widget.verifiedService ?? FirestoreVerifiedService();
  late final DisplayNameService _displayNameService =
      widget.displayNameService ?? FirestoreDisplayNameService();

  int _index = 0;
  String _marketSection = 'money';
  late bool _myanmar = widget.initialMyanmar;
  late final LanguageStorage _languageStorage =
      widget.languageStorage ?? createLanguageStorage();
  // The order just confirmed on the Marketplace, while its
  // escrow chat route is open: the route listens to this so the
  // Firestore id can attach when the background persist lands,
  // without resetting the chat. The nonce bumps on every
  // landing and keys the pushed screen, so a new order always
  // starts a fresh chat (messages at the latest, input visible)
  // even when its content is identical to the previous order's.
  final _activeEscrow =
      ValueNotifier<({Order order, String? orderId, int nonce})?>(null);
  int _escrowNonce = 0;
  // Foreground-notification banner (see _onForegroundMessage):
  // the message being shown, with its resolved title/body.
  // Red badge on the Orders tab + installed-PWA app icon:
  // total UNREAD chat messages across role-scoped open orders
  // (Gary 2026-12-19 — not the open-order count; entering a
  // chat clears its share). Fed by UnreadBadges.total.
  StreamSubscription<String>? _badgeRoleSub;
  StreamSubscription<List<Order>>? _badgeOrdersSub;
  String _badgeScope = '';
  bool _appBadgeSent = false;
  int _lastBadgeCount = 0;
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
    // Badge count follows sign-in + role resolution (agent
    // role arrives async; the scope key resubscribes then,
    // same lesson as the Orders tab stream).
    _authService.addListener(_refreshBadgeSubscription);
    _badgeRoleSub =
        _authService.roleStream.listen((_) => _refreshBadgeSubscription());
    _unreadBadges.total.addListener(_onUnreadTotalChanged);
    _refreshBadgeSubscription();
    // Unlock WebAudio on the first tap so the foreground
    // notification chime is allowed by autoplay policy.
    primeNotificationSound();
  }

  @override
  void dispose() {
    _fcmService.lastMessage.removeListener(_onForegroundMessage);
    _authService.removeListener(_refreshBadgeSubscription);
    _badgeRoleSub?.cancel();
    _badgeOrdersSub?.cancel();
    _unreadBadges.total.removeListener(_onUnreadTotalChanged);
    _unreadBadges.dispose();
    _bannerTimer?.cancel();
    _activeEscrow.dispose();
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
    // Already viewing this order's chat: no banner/chime and
    // no bell increment (FcmService marks it read on arrival).
    if (_fcmService.activeOrderId != null &&
        msg.data['orderId'] == _fcmService.activeOrderId &&
        msg.data['type'] != 'boost_message') {
      return;
    }
    if (_fcmService.activeBoostThreadId != null &&
        msg.data['type'] == 'boost_message' &&
        (msg.data['boostUserId'] == _fcmService.activeBoostThreadId ||
            msg.data['orderId'] == _fcmService.activeBoostThreadId)) {
      return;
    }
    _bannerTimer?.cancel();
    setState(() {
      _bannerMessage = msg;
      _bannerTitle = title;
      _bannerBody = body;
    });
    _bannerTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _bannerMessage = null);
    });
    // Ring + buzz with the banner (app open = no system
    // notification sound). Guarded inside; never throws.
    (widget.notificationSoundPlayer ?? playNotificationSound)();
  }

  /// (Re)subscribes the badge count to the role-scoped orders
  /// stream: admin all, agent incoming + own-as-buyer merged,
  /// user own; signed out clears tab + app-icon badges. The
  /// scope key avoids resubscribing on every auth notify.
  void _refreshBadgeSubscription() {
    final uid = _authService.uid;
    final role = _authService.currentRole;
    final scope = uid == null
        ? 'out'
        : '$uid-$role-${_authService.isAdmin}';
    if (scope == _badgeScope) return;
    _badgeScope = scope;
    _badgeOrdersSub?.cancel();
    _badgeOrdersSub = null;
    if (uid == null) {
      _unreadBadges.setOrders(null, const []);
      _setBadgeCount(0);
      return;
    }
    final Stream<List<Order>> stream;
    if (_authService.isAdmin || role == 'admin') {
      stream = _ordersService.watchAllOrders();
    } else if (role == 'agent') {
      stream = mergeOrderStreams(
        _ordersService.watchOrdersForAgent(uid),
        _ordersService.watchOrdersForBuyer(uid),
      );
    } else {
      stream = _ordersService.watchOrdersForBuyer(uid);
    }
    _badgeOrdersSub = stream.listen(
      (orders) => _unreadBadges.setOrders(uid, openOrders(orders)),
      // A denied/failed stream keeps the last count rather
      // than crashing or falsely clearing; the Orders tab
      // itself surfaces the error visibly.
      onError: (Object e) =>
          debugPrint('TrustPay: badge orders stream error: $e'),
    );
  }

  void _onUnreadTotalChanged() => _setBadgeCount(_unreadBadges.total.value);

  void _setBadgeCount(int count) {
    // Always send the first value: a stale icon badge from a
    // previous session must clear even when the count is 0.
    if (_appBadgeSent && _lastBadgeCount == count) return;
    _appBadgeSent = true;
    _lastBadgeCount = count;
    // Installed-PWA home-screen icon badge (best-effort,
    // guarded inside; unsupported browsers no-op).
    (widget.appBadgeSetter ?? setAppBadgeCount)(count);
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
    final url = msg.data['url'] as String?;
    final tab = tabIndexForNotificationUrl(url);
    _dismissBanner();
    if (tab != null && tab != _index) setState(() => _index = tab);
    // Boost chat has no bottom tab either: land on Profile,
    // then open that thread (Admin reply view when the uid is
    // another user's; the screen + rules enforce access).
    if ((url ?? '').toLowerCase().contains('boost-chat') ||
        msg.data['type'] == 'boost_message') {
      final uid = (msg.data['boostUserId'] as String?) ??
          (msg.data['orderId'] as String?) ??
          Uri.tryParse(url ?? '')?.queryParameters['uid'];
      _navigatorKey.currentState?.push(
        MaterialPageRoute(
          builder: (_) => BoostChatScreen(
            l10n: l10n,
            myanmar: _myanmar,
            onLanguageChanged: _setLanguage,
            threadUserId: (uid == null || uid.isEmpty) ? null : uid,
          ),
        ),
      );
      return;
    }
    // Support has no bottom tab: land on Profile, then open
    // Help & Support (where the support form lives).
    if ((url ?? '').toLowerCase().contains('support')) {
      _navigatorKey.currentState?.push(
        MaterialPageRoute(
          builder: (_) => HelpScreen(
            l10n: l10n,
            myanmar: _myanmar,
            onLanguageChanged: _setLanguage,
          ),
        ),
      );
    }
  }

  /// Marketplace order-card confirm: land in the escrow chat
  /// IMMEDIATELY with the local order — pushed as a route above
  /// the Orders tab list, so Back returns to the list (which now
  /// contains the order) — then persist the order in Firestore
  /// in the background (status 'pending_agent') and attach the
  /// returned id when it lands. Awaiting the Firestore write
  /// first left the user sitting on the Marketplace with no
  /// feedback for the network round-trip.
  /// Degraded mode (Firebase unavailable / offline): the write
  /// fails, the chat stays local-only, and _persistOrder shows
  /// the failure instead of hiding it.
  void _openEscrow(Order order) {
    final nonce = ++_escrowNonce;
    _activeEscrow.value = (order: order, orderId: null, nonce: nonce);
    setState(() => _index = 2); // Orders tab, under the chat route.
    _navigatorKey.currentState?.push(
      MaterialPageRoute(
        builder: (_) => _ActiveEscrowRoute(
          active: _activeEscrow,
          l10n: l10n,
          myanmar: _myanmar,
          onLanguageChanged: _setLanguage,
        ),
      ),
    );
    unawaited(_persistOrder(order, nonce));
  }

  Future<void> _persistOrder(Order order, int nonce) async {
    try {
      final buyerId = _authService.uid;
      if (buyerId == null) {
        // The Marketplace gate blocks signed-out orders, so this
        // is only a sign-out race — still say so, never leave a
        // silent local-only chat the agent/admin cannot see.
        _showSnackBar(l10n('signInToOrder'));
        return;
      }
      final withBuyer = order.copyWith(
        buyerId: buyerId,
        agentId: order.resolvedAgentId,
      );
      // Account orders reserve + create server-side via the
      // reserveAccountOrder function (one account, one buyer;
      // no client reserve write); money orders create
      // directly as before. The returned order is the
      // server's copy when the fetch landed.
      final placed = withBuyer.isAccount
          ? await _accountListingsService.reserveAndCreateOrder(withBuyer)
          : withBuyer.copyWith(
              id: await _ordersService.createOrder(withBuyer));
      if (!mounted || nonce != _escrowNonce) return;
      _activeEscrow.value = (
        order: placed,
        orderId: placed.id,
        nonce: nonce,
      );
    } catch (e) {
      // Optimistic landing stays, but the failure is VISIBLE:
      // a rejected create means the agent and Admin Gary see
      // nothing, and the buyer must know. The Firebase error
      // code (e.g. permission-denied) makes a screenshot
      // diagnostic; the code alone carries no sensitive data.
      debugPrint(
          'TrustPay: createOrder failed, staying on local escrow: $e');
      final code = e is FirebaseException ? ' (${e.code})' : '';
      // Account reserve failures are localized by code —
      // the buyer must know whether to retry, sign in, or
      // stop (sold), and never to pay on an uncertain one.
      final reserveMessage = e is AccountReserveException
          ? switch (e.code) {
              'unavailable' => l10n('accountUnavailable'),
              'own_listing' => l10n('cannotBuyOwnAccount'),
              'unauthenticated' => l10n('signInToBuy'),
              'network' || 'timeout' => l10n('reserveNetworkError'),
              _ => l10n('somethingWentWrong'),
            }
          : null;
      _showSnackBar(
          reserveMessage ?? '${l10n('somethingWentWrong')}$code');
    }
  }

  /// Home category cards land on the Marketplace tab with the
  /// matching sub-tab selected (money / monetized / game).
  void _openMarketSection(String section) {
    setState(() {
      _index = 1;
      _marketSection = section;
    });
  }

  void _showSnackBar(String message) {
    _messengerKey.currentState
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      HomeScreen(
        l10n: l10n,
        onOpenMoney: () => _openMarketSection('money'),
        onOpenAccountMarket: _openMarketSection,
        onLanguageChanged: _setLanguage,
      ),
      MarketplaceScreen(
        l10n: l10n,
        onOpenEscrow: _openEscrow,
        myanmar: _myanmar,
        onLanguageChanged: _setLanguage,
        section: _marketSection,
        onSectionChanged: (s) => setState(() => _marketSection = s),
      ),
      // Orders tab: role-scoped order list (admin all, agent
      // incoming + own, user own, signed-out sign-in prompt).
      OrdersScreen(
        l10n: l10n,
        myanmar: _myanmar,
        onLanguageChanged: _setLanguage,
      ),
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
        ChangeNotifierProvider<UnreadBadges>.value(value: _unreadBadges),
        Provider<ApplicationsService>.value(value: _applicationsService),
        Provider<TelegramService>.value(value: _telegramService),
        Provider<AccountListingsService>.value(
            value: _accountListingsService),
        Provider<AdminQueuesService>.value(
            value: _adminQueuesService),
        Provider<SupportService>.value(value: _supportService),
        Provider<BoostChatService>.value(value: _boostChatService),
        Provider<VerifiedService>.value(value: _verifiedService),
        Provider<DisplayNameService>.value(value: _displayNameService),
        ChangeNotifierProvider(create: (_) => RatesStore()),
      ],
      child: MaterialApp(
        // Live language above the Navigator: pushed routes
        // (escrow chat) rebuild in place on toggle, never pop.
        builder: (context, child) => LanguageScope(
          myanmar: _myanmar,
          child: child ?? const SizedBox.shrink(),
        ),
        navigatorKey: _navigatorKey,
        scaffoldMessengerKey: _messengerKey,
        title: 'TrustPay',
        debugShowCheckedModeBanner: false,
        theme: TpTheme.light(),
        // The bell in TpAppBar navigates here by name, so the
        // AppBar never imports the Notifications screen (no
        // import cycle). The route is built with the current
        // language and services.
        onGenerateRoute: (settings) {
          if (settings.name == '/support' ||
              settings.name == '/help') {
            return MaterialPageRoute(
              builder: (_) => HelpScreen(
                l10n: l10n,
                myanmar: _myanmar,
                onLanguageChanged: _setLanguage,
              ),
            );
          }
          final routeUri = Uri.tryParse(settings.name ?? '');
          if (routeUri != null &&
              (routeUri.path == '/boost-chat' ||
                  routeUri.path == '/boost')) {
            final uid = routeUri.queryParameters['uid'];
            return MaterialPageRoute(
              builder: (_) => (uid == null || uid.isEmpty) &&
                      _authService.isAdmin
                  ? BoostChatListScreen(
                      l10n: l10n,
                      myanmar: _myanmar,
                      onLanguageChanged: _setLanguage,
                    )
                  : BoostChatScreen(
                      l10n: l10n,
                      myanmar: _myanmar,
                      onLanguageChanged: _setLanguage,
                      threadUserId:
                          (uid == null || uid.isEmpty) ? null : uid,
                    ),
            );
          }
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
                icon: ValueListenableBuilder<int>(
                  valueListenable: _unreadBadges.total,
                  builder: (_, count, __) => TpBadgedIcon(
                    icon: Icons.receipt_long_outlined,
                    count: count,
                    badgeKey: const ValueKey('ordersTabBadge'),
                  ),
                ),
                activeIcon: ValueListenableBuilder<int>(
                  valueListenable: _unreadBadges.total,
                  builder: (_, count, __) => TpBadgedIcon(
                    icon: Icons.receipt_long,
                    count: count,
                    badgeKey: const ValueKey('ordersTabBadge'),
                  ),
                ),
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


/// The escrow chat route pushed on Marketplace order confirm.
/// Listens to the active-order notifier so the Firestore id
/// attaches when the background persist lands — same screen
/// (keyed by landing nonce), so typed messages and scroll
/// position survive the id arriving.
class _ActiveEscrowRoute extends StatelessWidget {
  final ValueNotifier<({Order order, String? orderId, int nonce})?> active;
  final L10n l10n;
  final bool myanmar;
  final ValueChanged<bool> onLanguageChanged;
  const _ActiveEscrowRoute({
    required this.active,
    required this.l10n,
    required this.myanmar,
    required this.onLanguageChanged,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<
        ({Order order, String? orderId, int nonce})?>(
      valueListenable: active,
      builder: (context, value, _) {
        if (value == null) return const SizedBox.shrink();
        return PushedEscrowScreen(
          key: ValueKey('escrow-${value.nonce}'),
          l10n: l10n,
          order: value.order,
          orderId: value.orderId,
          myanmar: myanmar,
          onLanguageChanged: onLanguageChanged,
        );
      },
    );
  }
}
