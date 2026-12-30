// Boost Admin chat (Gary 2026-12-28): gold button on the
// Boost screen for every signed-in user, one persistent
// thread, Admin Panel list + reply, unread badges both sides.
import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:trustpay/l10n.dart';
import 'package:trustpay/language_scope.dart';
import 'package:trustpay/screens/boost_chat_screen.dart';
import 'package:trustpay/screens/boost_screen.dart';
import 'package:trustpay/screens/profile_screen.dart';
import 'package:trustpay/services/auth_service.dart';
import 'package:trustpay/services/boost_chat_service.dart';
import 'package:trustpay/widgets.dart';

Future<void> _loadFonts() async {
  Future<void> load(String family, String path) async {
    final bytes = await File(path).readAsBytes();
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.view(bytes.buffer)));
    await loader.load();
  }

  const m = '/home/hatch/flutter/bin/cache/artifacts/material_fonts';
  await load('Roboto', '$m/Roboto-Regular.ttf');
  await load('Roboto', '$m/Roboto-Bold.ttf');
  await load(
    'Noto Sans Myanmar',
    '/usr/share/fonts/truetype/noto/NotoSansMyanmar-Regular.ttf',
  );
  await load(
    'Noto Sans Myanmar',
    '/usr/share/fonts/truetype/noto/NotoSansMyanmar-Bold.ttf',
  );
  await load('MaterialIcons', '$m/MaterialIcons-Regular.otf');
}

class _FakeAuth extends ChangeNotifier implements AuthService {
  _FakeAuth({
    this.signedIn = true,
    this.role = 'user',
    this.name = 'Aung Min',
  });

  bool signedIn;
  String role;
  String name;
  int signInCalls = 0;

  @override
  User? get currentUser => null;
  @override
  String? get uid => !signedIn
      ? null
      : role == 'admin'
          ? 'admin1'
          : 'user1';
  @override
  Stream<User?> get authStateChanges => Stream.value(null);
  @override
  Future<void> signInWithGoogle() async => signInCalls++;
  @override
  Future<void> signOut() async {}
  @override
  bool get isSignedIn => signedIn;
  @override
  bool get isAdmin => role == 'admin';
  @override
  Stream<String> get roleStream => Stream.value(role);
  @override
  String get currentRole => role;
  @override
  bool get currentVerified => false;
  @override
  String? get currentDisplayName => name;
  @override
  String? get currentIntent => 'user';
  @override
  bool get intentLoaded => true;
  @override
  Future<void> saveIntent(String intent) async {}
}

class _FakeBoostChat implements BoostChatService {
  _FakeBoostChat() {
    threads['user1'] = BoostChatThread(
      userId: 'user1',
      userName: 'Aung Min',
      userEmail: 'aung@example.com',
      userRole: 'agent',
      lastMessageId: 'm2',
      lastMessageText: 'ရပါတယ်၊ ဈေးပြောပေးမယ်',
      lastSenderId: 'admin1',
      lastSenderRole: 'admin',
      lastMessageAt: DateTime(2026, 12, 28, 10, 5),
      userUnreadCount: 2,
      adminUnreadCount: 0,
    );
    threads['user2'] = BoostChatThread(
      userId: 'user2',
      userName: 'Su Su',
      userEmail: 'su@example.com',
      userRole: 'user',
      lastMessageId: 'm9',
      lastMessageText: 'Boost လုပ်ချင်ပါတယ်',
      lastSenderId: 'user2',
      lastSenderRole: 'user',
      lastMessageAt: DateTime(2026, 12, 28, 11, 0),
      userUnreadCount: 0,
      adminUnreadCount: 3,
    );
    messages['user1'] = [
      BoostChatMessage(
        id: 'm1',
        senderId: 'user1',
        senderRole: 'user',
        senderName: 'Aung Min',
        text: 'Boost ဈေး ဘယ်လောက်လဲ',
        createdAt: DateTime(2026, 12, 28, 10, 0),
      ),
      BoostChatMessage(
        id: 'm2',
        senderId: 'admin1',
        senderRole: 'admin',
        senderName: 'Admin',
        text: 'ရပါတယ်၊ ဈေးပြောပေးမယ်',
        createdAt: DateTime(2026, 12, 28, 10, 5),
      ),
    ];
    messages['user2'] = [
      BoostChatMessage(
        id: 'm9',
        senderId: 'user2',
        senderRole: 'user',
        senderName: 'Su Su',
        text: 'Boost လုပ်ချင်ပါတယ်',
        createdAt: DateTime(2026, 12, 28, 11, 0),
      ),
    ];
  }

  final threads = <String, BoostChatThread>{};
  final messages = <String, List<BoostChatMessage>>{};
  final _changes = StreamController<void>.broadcast();
  bool failSend = false;
  bool failLoad = false;
  final sent = <String>[];
  final markReads = <String>[];

  void _emit() => _changes.add(null);

  @override
  Stream<BoostChatThread?> watchThread(String userId) async* {
    if (failLoad) throw StateError('load failed');
    yield threads[userId];
    yield* _changes.stream.map((_) => threads[userId]);
  }

  @override
  Stream<List<BoostChatThread>> watchAllThreads() async* {
    if (failLoad) throw StateError('load failed');
    List<BoostChatThread> current() {
      final list = threads.values.toList()
        ..sort((a, b) => (b.lastMessageAt ?? DateTime(0))
            .compareTo(a.lastMessageAt ?? DateTime(0)));
      return list;
    }

    yield current();
    yield* _changes.stream.map((_) => current());
  }

  @override
  Stream<List<BoostChatMessage>> watchMessages(String userId) async* {
    if (failLoad) throw StateError('load failed');
    yield List.of(messages[userId] ?? const []);
    yield* _changes.stream
        .map((_) => List.of(messages[userId] ?? const []));
  }

  @override
  Future<void> sendMessage({
    required String threadUserId,
    required String senderId,
    required String senderName,
    required String senderEmail,
    required String senderAccountRole,
    required bool isAdminSender,
    required String text,
  }) async {
    if (failSend) throw StateError('send failed');
    sent.add('$threadUserId:$senderId:$text');
    final list = messages.putIfAbsent(threadUserId, () => []);
    list.add(BoostChatMessage(
      id: 'm${list.length + 100}',
      senderId: senderId,
      senderRole: isAdminSender ? 'admin' : 'user',
      senderName: isAdminSender ? 'Admin' : senderName,
      text: text,
      createdAt: DateTime(2026, 12, 28, 12, 0),
    ));
    final old = threads[threadUserId];
    threads[threadUserId] = BoostChatThread(
      userId: threadUserId,
      userName: old?.userName ?? senderName,
      userEmail: old?.userEmail ?? senderEmail,
      userRole: old?.userRole ?? senderAccountRole,
      lastMessageId: list.last.id,
      lastMessageText: text,
      lastSenderId: senderId,
      lastSenderRole: isAdminSender ? 'admin' : 'user',
      lastMessageAt: DateTime(2026, 12, 28, 12, 0),
      userUnreadCount: isAdminSender ? (old?.userUnreadCount ?? 0) + 1 : 0,
      adminUnreadCount: isAdminSender ? 0 : (old?.adminUnreadCount ?? 0) + 1,
    );
    _emit();
  }

  @override
  Future<void> markRead({
    required String threadUserId,
    required bool isAdmin,
  }) async {
    markReads.add('$threadUserId:$isAdmin');
    final old = threads[threadUserId];
    if (old == null) return;
    threads[threadUserId] = BoostChatThread(
      userId: old.userId,
      userName: old.userName,
      userEmail: old.userEmail,
      userRole: old.userRole,
      lastMessageId: old.lastMessageId,
      lastMessageText: old.lastMessageText,
      lastSenderId: old.lastSenderId,
      lastSenderRole: old.lastSenderRole,
      lastMessageAt: old.lastMessageAt,
      userUnreadCount: isAdmin ? old.userUnreadCount : 0,
      adminUnreadCount: isAdmin ? 0 : old.adminUnreadCount,
    );
    _emit();
  }
}

const _en = L10n(false);
const _my = L10n(true);

Widget _wrap(_FakeAuth auth, _FakeBoostChat svc, Widget child) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthService>.value(value: auth),
      Provider<BoostChatService>.value(value: svc),
    ],
    child: MaterialApp(theme: TpTheme.light(), home: child),
  );
}

Future<void> _pump390(WidgetTester tester, Widget widget) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(widget);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(_loadFonts);

  test('Boost copy points at the chat button, never an order chat', () {
    for (final l in [_en, _my]) {
      expect(l('boostNextStepBody'), isNot(contains('order chat')));
      expect(l('boostNextStepBody'), isNot(contains('အော်ဒါ chat')));
      expect(l('boostChatButton'), isNotEmpty);
    }
    expect(_my('boostChatButton'), 'Admin နဲ့ စကားပြောရန်');
    expect(_en('privacyUpdated'), contains('28 December 2026'));
    expect(_en('pvCollectBody'), contains('Boost chat'));
  });

  testWidgets('signed out: sign-in prompt, no chat button', (tester) async {
    final auth = _FakeAuth(signedIn: false);
    await _pump390(
      tester,
      _wrap(
        auth,
        _FakeBoostChat(),
        BoostScreen(l10n: _my, myanmar: true, onLanguageChanged: (_) {}),
      ),
    );
    await tester.drag(find.byType(ListView).first, const Offset(0, -700));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('boostChatButton')), findsNothing);
    expect(find.text(_my('signInToBoostChat')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('boostSignInButton')));
    await tester.pumpAndSettle();
    expect(auth.signInCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'signed-in user: gold button + unread badge opens chat, '
      'Admin red mark, mark-read, send + failure visible',
      (tester) async {
    final svc = _FakeBoostChat();
    await _pump390(
      tester,
      _wrap(
        _FakeAuth(role: 'agent'),
        svc,
        BoostScreen(l10n: _my, myanmar: true, onLanguageChanged: (_) {}),
      ),
    );
    await tester.drag(find.byType(ListView).first, const Offset(0, -700));
    await tester.pumpAndSettle();
    expect(find.text(_my('boostChatButton')), findsOneWidget);
    expect(find.byKey(const ValueKey('boostChatUnreadBadge')), findsOneWidget);
    expect(find.text('2'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('boostChatButton')));
    await tester.pumpAndSettle();
    expect(find.text(_my('boostChatTitle')), findsOneWidget);
    expect(find.text('Boost ဈေး ဘယ်လောက်လဲ'), findsOneWidget);
    expect(find.byKey(const ValueKey('boostAdminRedMark')), findsOneWidget);
    expect(svc.markReads, contains('user1:false'));

    await tester.enterText(
      find.byKey(const ValueKey('boostChatInput')),
      'တစ်လ ဘယ်လောက်လဲ',
    );
    await tester.tap(find.byKey(const ValueKey('boostChatSendButton')));
    await tester.pumpAndSettle();
    expect(svc.sent, ['user1:user1:တစ်လ ဘယ်လောက်လဲ']);
    expect(find.text('တစ်လ ဘယ်လောက်လဲ'), findsOneWidget);

    svc.failSend = true;
    await tester.enterText(
      find.byKey(const ValueKey('boostChatInput')),
      'ထပ်မေးမယ်',
    );
    await tester.tap(find.byKey(const ValueKey('boostChatSendButton')));
    await tester.pumpAndSettle();
    expect(find.textContaining(_my('somethingWentWrong')), findsOneWidget);
    // Typed text is kept, never a fake sent bubble.
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('boostChatInput')),
    );
    expect(field.controller?.text, 'ထပ်မေးမယ်');
    expect(tester.takeException(), isNull);
  });

  testWidgets('language switch inside Boost chat keeps typed text',
      (tester) async {
    var myanmar = false;
    await _pump390(
      tester,
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>.value(
            value: _FakeAuth(),
          ),
          Provider<BoostChatService>.value(value: _FakeBoostChat()),
        ],
        child: StatefulBuilder(
          builder: (context, setState) => MaterialApp(
            theme: TpTheme.light(),
            builder: (context, child) => LanguageScope(
              myanmar: myanmar,
              child: child ?? const SizedBox.shrink(),
            ),
            home: BoostChatScreen(
              l10n: L10n(myanmar),
              myanmar: myanmar,
              onLanguageChanged: (v) => setState(() => myanmar = v),
            ),
          ),
        ),
      ),
    );
    expect(find.text(_en('boostChatTitle')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('boostChatInput')),
      'hello boost',
    );
    await tester.tap(find.text('EN'));
    await tester.pumpAndSettle();
    expect(find.text(_my('boostChatTitle')), findsOneWidget);
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('boostChatInput')),
    );
    expect(field.controller?.text, 'hello boost');
    expect(tester.takeException(), isNull);
  });

  testWidgets('admin: Boost chats list badge, tap thread, reply',
      (tester) async {
    final svc = _FakeBoostChat();
    await _pump390(
      tester,
      _wrap(
        _FakeAuth(role: 'admin', name: 'Arnold 77'),
        svc,
        Scaffold(
          body: ListView(
            children: [
              BoostChatsSection(l10n: _my, onLanguageChanged: (_) {}),
            ],
          ),
        ),
      ),
    );
    expect(find.text(_my('boostChats')), findsOneWidget);
    expect(find.text('Su Su'), findsOneWidget);
    expect(find.text('3'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('boostThread_user2')));
    await tester.pumpAndSettle();
    expect(find.text('Su Su'), findsWidgets);
    expect(find.text('Boost လုပ်ချင်ပါတယ်'), findsOneWidget);
    expect(svc.markReads, contains('user2:true'));
    await tester.enterText(
      find.byKey(const ValueKey('boostChatInput')),
      'ဟုတ်ကဲ့၊ ဈေးပြောပေးမယ်',
    );
    await tester.tap(find.byKey(const ValueKey('boostChatSendButton')));
    await tester.pumpAndSettle();
    expect(svc.sent, ['user2:admin1:ဟုတ်ကဲ့၊ ဈေးပြောပေးမယ်']);
    expect(find.byKey(const ValueKey('boostAdminRedMark')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('admin Boost screen button opens the chats list',
      (tester) async {
    await _pump390(
      tester,
      _wrap(
        _FakeAuth(role: 'admin', name: 'Arnold 77'),
        _FakeBoostChat(),
        BoostScreen(l10n: _my, myanmar: true, onLanguageChanged: (_) {}),
      ),
    );
    await tester.drag(find.byType(ListView).first, const Offset(0, -700));
    await tester.pumpAndSettle();
    expect(find.text(_my('boostChats')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('boostChatButton')));
    await tester.pumpAndSettle();
    expect(find.text('Su Su'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('load failure is visible, not an empty chat', (tester) async {
    final svc = _FakeBoostChat()..failLoad = true;
    await _pump390(
      tester,
      _wrap(
        _FakeAuth(),
        svc,
        BoostChatScreen(
          l10n: _my,
          myanmar: true,
          onLanguageChanged: (_) {},
        ),
      ),
    );
    expect(find.byKey(const ValueKey('boostChatLoadError')), findsOneWidget);
    expect(find.text(_my('boostChatLoadFailed')), findsWidgets);
  });

  testWidgets('Profile Boost row carries the unread badge', (tester) async {
    await _pump390(
      tester,
      _wrap(
        _FakeAuth(),
        _FakeBoostChat(),
        Scaffold(
          body: ProfileScreen(
            l10n: _my,
            onOpenOrders: () {},
            onLanguageChanged: (_) {},
          ),
        ),
      ),
    );
    await tester.drag(find.byType(ListView).first, const Offset(0, -350));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('profileBoostUnreadBadge')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('golden: Boost screen Myanmar 390px signed in', (tester) async {
    await _pump390(
      tester,
      _wrap(
        _FakeAuth(role: 'agent'),
        _FakeBoostChat(),
        BoostScreen(l10n: _my, myanmar: true, onLanguageChanged: (_) {}),
      ),
    );
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/boost_screen_my_390.png'),
    );
  });

  testWidgets('golden: Boost chat Myanmar 390px', (tester) async {
    await _pump390(
      tester,
      _wrap(
        _FakeAuth(role: 'agent'),
        _FakeBoostChat(),
        BoostChatScreen(
          l10n: _my,
          myanmar: true,
          onLanguageChanged: (_) {},
        ),
      ),
    );
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/boost_chat_my_390.png'),
    );
  });

  testWidgets('golden: Admin Boost chats Myanmar 390px', (tester) async {
    await _pump390(
      tester,
      _wrap(
        _FakeAuth(role: 'admin', name: 'Arnold 77'),
        _FakeBoostChat(),
        BoostChatListScreen(
          l10n: _my,
          myanmar: true,
          onLanguageChanged: (_) {},
        ),
      ),
    );
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/boost_chats_admin_my_390.png'),
    );
  });
}
