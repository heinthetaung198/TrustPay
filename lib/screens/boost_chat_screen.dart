import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n.dart';
import '../language_scope.dart';
import '../name_screening.dart';
import '../services/auth_service.dart';
import '../services/boost_chat_service.dart';
import '../services/fcm_service.dart';
import '../tp_app_bar.dart';
import '../widgets.dart';

/// Boost Admin chat (Gary 2026-12-28): one persistent thread
/// per signed-in user, two-way with Admin. The same screen is
/// the user's own chat (from the Boost screen button) and
/// Admin's reply view (from Admin Panel → Boost chats, with
/// [threadUserId] set to that user). Admin messages keep the
/// pale-red box + red ADMIN mark from escrow chat.
class BoostChatScreen extends StatefulWidget {
  final L10n l10n;
  final bool myanmar;
  final ValueChanged<bool> onLanguageChanged;

  /// Null = the signed-in user's own thread. Admin passes the
  /// other user's uid when replying from the Boost chats list.
  final String? threadUserId;

  const BoostChatScreen({
    required this.l10n,
    required this.myanmar,
    required this.onLanguageChanged,
    this.threadUserId,
    super.key,
  });

  @override
  State<BoostChatScreen> createState() => _BoostChatScreenState();
}

class _BoostChatScreenState extends State<BoostChatScreen> {
  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  bool _sending = false;
  int _lastMessageCount = -1;
  String? _markReadAttemptedFor;
  FcmService? _fcm;
  String? _activeThreadId;

  L10n get l10n => LanguageScope.l10nOf(context, widget.l10n);

  // read, not watch: _send/_maybeMarkRead call this from
  // callbacks, where watch would throw. The service instance
  // is stable for the app's lifetime.
  BoostChatService get _service =>
      context.read<BoostChatService?>() ?? FirestoreBoostChatService();

  @override
  void dispose() {
    if (_fcm?.activeBoostThreadId == _activeThreadId) {
      _fcm?.activeBoostThreadId = null;
    }
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    if (!_scrollController.hasClients) return;
    _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
  }

  String _errorText(Object error) {
    final code = error is FirebaseException ? ' (${error.code})' : '';
    return '${l10n('somethingWentWrong')}$code';
  }

  void _showError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(_errorText(error))));
  }

  void _maybeMarkRead(
    BoostChatThread? thread, {
    required String threadUserId,
    required bool isAdmin,
  }) {
    if (thread == null) return;
    final unread = isAdmin ? thread.adminUnreadCount : thread.userUnreadCount;
    if (unread <= 0) return;
    final attemptKey = '${thread.lastMessageId}:$unread:$isAdmin';
    if (_markReadAttemptedFor == attemptKey) return;
    _markReadAttemptedFor = attemptKey;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await _service.markRead(threadUserId: threadUserId, isAdmin: isAdmin);
      } catch (e) {
        _showError(e);
      }
    });
  }

  Future<void> _send({
    required AuthService auth,
    required String threadUserId,
  }) async {
    final text = _controller.text.trim();
    final uid = auth.uid;
    if (text.isEmpty || uid == null || _sending) return;
    setState(() => _sending = true);
    try {
      await _service.sendMessage(
        threadUserId: threadUserId,
        senderId: uid,
        senderName: auth.currentDisplayName ?? '',
        senderEmail: auth.currentUser?.email ?? '',
        senderAccountRole: auth.currentRole,
        isAdminSender: auth.isAdmin,
        text: text,
      );
      if (!mounted) return;
      _controller.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
    } catch (e) {
      // Keep the typed text: a failed send must never look sent.
      _showError(e);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService?>();
    final signedIn = auth != null && auth.isSignedIn && auth.uid != null;
    return Scaffold(
      appBar: TpAppBar(
        l10n: l10n,
        myanmar: l10n.my,
        onLanguageChanged: widget.onLanguageChanged,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: !signedIn
              ? _signedOut(auth)
              : _chat(auth, widget.threadUserId ?? auth.uid!),
        ),
      ),
    );
  }

  Widget _signedOut(AuthService? auth) {
    return ListView(
      children: [
        TpScreenHeader(
          icon: Icons.rocket_launch,
          title: l10n('boostChatTitle'),
          iconBackground: TpColors.goldLight,
          iconColor: TpColors.gold,
        ),
        const SizedBox(height: 6),
        InfoCard(
          title: l10n('boostChatButton'),
          body: l10n('signInToBoostChat'),
          icon: Icons.chat_outlined,
          highlight: TpColors.goldLight,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
          child: SizedBox(
            height: 44,
            child: GoogleSignInButton(
              key: const ValueKey('boostChatSignInButton'),
              label: l10n('signInWithGoogle'),
              onPressed: auth == null
                  ? () => ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(l10n('servicesUnavailable'))),
                    )
                  : () async {
                      try {
                        await auth.signInWithGoogle();
                      } catch (e) {
                        _showError(e);
                      }
                    },
            ),
          ),
        ),
      ],
    );
  }

  Widget _chat(AuthService auth, String threadUserId) {
    if (!auth.isAdmin && threadUserId != auth.uid) {
      return ListView(
        children: [
          TpScreenHeader(icon: Icons.lock_outline, title: l10n('accessDenied')),
          InfoCard(
            title: l10n('accessDenied'),
            body: l10n('accessDeniedSub'),
            icon: Icons.lock_outline,
          ),
        ],
      );
    }

    // Foreground Boost notifications for the open thread are
    // read on arrival (no banner/bell increment), like escrow.
    _fcm = context.watch<FcmService?>();
    if (_activeThreadId != threadUserId) {
      _activeThreadId = threadUserId;
      _fcm?.activeBoostThreadId = threadUserId;
      _fcm?.markBoostRead(threadUserId);
    }

    return StreamBuilder<BoostChatThread?>(
      stream: _service.watchThread(threadUserId),
      builder: (context, threadSnap) {
        final thread = threadSnap.data;
        _maybeMarkRead(
          thread,
          threadUserId: threadUserId,
          isAdmin: auth.isAdmin,
        );
        return Column(
          children: [
            TpScreenHeader(
              icon: Icons.rocket_launch,
              title: auth.isAdmin && threadUserId != auth.uid
                  ? safeDisplayName(thread?.userName, fallback: 'User')
                  : l10n('boostChatTitle'),
              iconBackground: TpColors.goldLight,
              iconColor: TpColors.gold,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  auth.isAdmin && threadUserId != auth.uid
                      ? [
                          if ((thread?.userEmail ?? '').isNotEmpty)
                            thread!.userEmail,
                          _roleLabel(thread?.userRole ?? 'user'),
                        ].join(' · ')
                      : l10n('boostChatIntro'),
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: TpColors.muted,
                    height: kMyLineHeight,
                  ),
                ),
              ),
            ),
            if (threadSnap.hasError)
              _loadErrorLine(const ValueKey('boostChatThreadError')),
            Expanded(
              child: StreamBuilder<List<BoostChatMessage>>(
                stream: _service.watchMessages(threadUserId),
                builder: (context, snapshot) {
                  final messages = snapshot.data ?? const <BoostChatMessage>[];
                  if (messages.length != _lastMessageCount) {
                    _lastMessageCount = messages.length;
                    WidgetsBinding.instance.addPostFrameCallback(
                      (_) => _scrollToBottom(),
                    );
                  }
                  return Card(
                    margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    elevation: 0,
                    color: TpColors.card,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: const BorderSide(color: TpColors.border),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          if (snapshot.hasError)
                            _loadErrorLine(
                              const ValueKey('boostChatLoadError'),
                            ),
                          Expanded(
                            child:
                                messages.isEmpty &&
                                    snapshot.connectionState !=
                                        ConnectionState.waiting
                                ? Center(
                                    child: Padding(
                                      padding: const EdgeInsets.all(20),
                                      child: Text(
                                        l10n('boostChatEmpty'),
                                        key: const ValueKey('boostChatEmpty'),
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          color: TpColors.muted,
                                          height: kMyLineHeight,
                                        ),
                                      ),
                                    ),
                                  )
                                : ListView(
                                    controller: _scrollController,
                                    children: messages
                                        .map((m) => _bubble(m, auth.uid!))
                                        .toList(),
                                  ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(
                                child: TextField(
                                  key: const ValueKey('boostChatInput'),
                                  controller: _controller,
                                  minLines: 1,
                                  maxLines: 4,
                                  maxLength: kBoostChatMaxTextLength,
                                  textInputAction: TextInputAction.send,
                                  decoration: InputDecoration(
                                    hintText: l10n('boostChatHint'),
                                    hintStyle: const TextStyle(fontSize: 13),
                                    counterText: '',
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 8,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(20),
                                      borderSide: const BorderSide(
                                        color: TpColors.border,
                                      ),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(20),
                                      borderSide: const BorderSide(
                                        color: TpColors.border,
                                      ),
                                    ),
                                  ),
                                  onSubmitted: (_) => _send(
                                    auth: auth,
                                    threadUserId: threadUserId,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              InkWell(
                                key: const ValueKey('boostChatSendButton'),
                                onTap: _sending
                                    ? null
                                    : () => _send(
                                        auth: auth,
                                        threadUserId: threadUserId,
                                      ),
                                borderRadius: BorderRadius.circular(18),
                                child: CircleAvatar(
                                  radius: 18,
                                  backgroundColor: _sending
                                      ? TpColors.muted
                                      : TpColors.gold,
                                  child: _sending
                                      ? const SizedBox(
                                          width: 15,
                                          height: 15,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.send,
                                          size: 16,
                                          color: Colors.white,
                                        ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _loadErrorLine(Key key) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          l10n('boostChatLoadFailed'),
          key: key,
          style: const TextStyle(
            fontSize: 12.5,
            color: TpColors.red,
            height: kMyLineHeight,
          ),
        ),
      ),
    );
  }

  String _roleLabel(String role) => switch (role) {
    'agent' => l10n('roleAgent'),
    'agent-pending' => l10n('roleAgentPending'),
    'admin' => l10n('roleAdmin'),
    _ => l10n('roleUser'),
  };

  Widget _bubble(BoostChatMessage message, String myUid) {
    final isMe = message.senderId == myUid;
    final isAdminMsg = message.isAdmin;
    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        key: isAdminMsg ? const ValueKey('boostAdminChatBubble') : null,
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: const BoxConstraints(maxWidth: 280),
        decoration: BoxDecoration(
          color: isAdminMsg
              ? const Color(0xFFFEE2E2)
              : isMe
              ? TpColors.blue
              : TpColors.bg,
          border: isAdminMsg
              ? Border.all(color: TpColors.red, width: 1.2)
              : null,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(12),
            topRight: const Radius.circular(12),
            bottomLeft: Radius.circular(isMe ? 12 : 2),
            bottomRight: Radius.circular(isMe ? 2 : 12),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isAdminMsg) ...[
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.shield, size: 13, color: TpColors.red),
                  const SizedBox(width: 4),
                  Text(
                    l10n('adminLabel'),
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: TpColors.red,
                      height: kMyLineHeight,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Container(
                    key: const ValueKey('boostAdminRedMark'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: TpColors.red,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'ADMIN',
                      style: TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
            ] else if (!isMe) ...[
              Text(
                safeDisplayName(message.senderName, fallback: 'User'),
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: TpColors.muted,
                  height: kMyLineHeight,
                ),
              ),
              const SizedBox(height: 2),
            ],
            Text(
              message.text,
              style: TextStyle(
                fontSize: 13,
                color: (isMe && !isAdminMsg) ? Colors.white : TpColors.text,
                height: kMyLineHeight,
              ),
            ),
            if (message.time.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                message.time,
                style: TextStyle(
                  fontSize: 10,
                  color: (isMe && !isAdminMsg)
                      ? Colors.white70
                      : TpColors.muted,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Admin Boost chats list as its own pushed screen (the Boost
/// screen button for Admin, and the deep-link landing).
class BoostChatListScreen extends StatelessWidget {
  final L10n l10n;
  final bool myanmar;
  final ValueChanged<bool> onLanguageChanged;

  const BoostChatListScreen({
    required this.l10n,
    required this.myanmar,
    required this.onLanguageChanged,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final liveL10n = LanguageScope.l10nOf(context, l10n);
    final auth = context.watch<AuthService?>();
    return Scaffold(
      appBar: TpAppBar(
        l10n: liveL10n,
        myanmar: liveL10n.my,
        onLanguageChanged: onLanguageChanged,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: auth == null || !auth.isAdmin
              ? ListView(
                  children: [
                    TpScreenHeader(
                      icon: Icons.lock_outline,
                      title: liveL10n('accessDenied'),
                    ),
                    InfoCard(
                      title: liveL10n('accessDenied'),
                      body: liveL10n('accessDeniedSub'),
                      icon: Icons.lock_outline,
                    ),
                  ],
                )
              : ListView(
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    TpScreenHeader(
                      icon: Icons.rocket_launch,
                      title: liveL10n('boostChats'),
                      iconBackground: TpColors.goldLight,
                      iconColor: TpColors.gold,
                    ),
                    BoostChatsSection(
                      l10n: liveL10n,
                      onLanguageChanged: onLanguageChanged,
                      showTitle: false,
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// The Admin Panel Boost chats section: every thread, newest
/// first, red badge = total unread for Admin. Tapping a thread
/// opens the reply chat. Errors and the empty state are
/// visible, never a silent blank.
class BoostChatsSection extends StatelessWidget {
  final L10n l10n;
  final ValueChanged<bool> onLanguageChanged;
  final bool showTitle;

  const BoostChatsSection({
    required this.l10n,
    required this.onLanguageChanged,
    this.showTitle = true,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final liveL10n = LanguageScope.l10nOf(context, l10n);
    final service =
        context.watch<BoostChatService?>() ?? FirestoreBoostChatService();
    return StreamBuilder<List<BoostChatThread>>(
      stream: service.watchAllThreads(),
      builder: (context, snapshot) {
        final threads = snapshot.data ?? const <BoostChatThread>[];
        final unread = threads.fold<int>(
          0,
          (sum, t) => sum + t.adminUnreadCount,
        );
        final title = SectionTitle(liveL10n('boostChats'), badgeCount: unread);
        if (snapshot.hasError) {
          return Column(
            children: [
              if (showTitle) title,
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    liveL10n('somethingWentWrong'),
                    key: const ValueKey('boostChatsError'),
                    style: const TextStyle(
                      fontSize: 13,
                      color: TpColors.red,
                      height: kMyLineHeight,
                    ),
                  ),
                ),
              ),
            ],
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return Column(
            children: [
              if (showTitle) title,
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator(),
                ),
              ),
            ],
          );
        }
        if (threads.isEmpty) {
          return Column(
            children: [
              if (showTitle) title,
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    liveL10n('noBoostChats'),
                    key: const ValueKey('noBoostChats'),
                    style: const TextStyle(
                      fontSize: 13,
                      color: TpColors.muted,
                      height: kMyLineHeight,
                    ),
                  ),
                ),
              ),
            ],
          );
        }
        return Column(
          children: [
            if (showTitle) title,
            ...threads.map(
              (thread) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Card(
                  key: ValueKey('boostThread_${thread.userId}'),
                  margin: const EdgeInsets.only(bottom: 8),
                  elevation: 0,
                  color: TpColors.card,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: TpColors.border),
                  ),
                  child: ListTile(
                    dense: true,
                    leading: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: TpColors.goldLight,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.rocket_launch,
                        size: 18,
                        color: TpColors.gold,
                      ),
                    ),
                    title: Row(
                      children: [
                        Expanded(
                          child: Text(
                            safeDisplayName(thread.userName, fallback: 'User'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              height: kMyLineHeight,
                            ),
                          ),
                        ),
                        if (thread.adminUnreadCount > 0)
                          TpCountBadge(count: thread.adminUnreadCount),
                      ],
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          [
                            if (thread.userEmail.isNotEmpty) thread.userEmail,
                            _roleLabel(liveL10n, thread.userRole),
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: TpColors.muted,
                            height: kMyLineHeight,
                          ),
                        ),
                        Text(
                          thread.lastMessageText,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: thread.adminUnreadCount > 0
                                ? FontWeight.w700
                                : FontWeight.w400,
                            height: kMyLineHeight,
                          ),
                        ),
                      ],
                    ),
                    trailing: const Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: TpColors.muted,
                    ),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => BoostChatScreen(
                          l10n: liveL10n,
                          myanmar: liveL10n.my,
                          onLanguageChanged: onLanguageChanged,
                          threadUserId: thread.userId,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  String _roleLabel(L10n l10n, String role) => switch (role) {
    'agent' => l10n('roleAgent'),
    'agent-pending' => l10n('roleAgentPending'),
    'admin' => l10n('roleAdmin'),
    _ => l10n('roleUser'),
  };
}
