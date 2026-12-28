import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';

import '../l10n.dart';
import '../language_scope.dart';
import '../services/fcm_service.dart';
import '../tp_app_bar.dart';
import '../widgets.dart';

/// Notifications list, opened by the bell button in the AppBar.
///
/// Lists the foreground push messages this session received
/// (newest first), so a banner that already auto-dismissed — or a
/// message that arrived while the user was on another tab — can
/// still be read. Background messages arrive as phone
/// notifications from the system tray and are not in this list.
///
/// The list is in-memory only: it holds what [FcmService]
/// recorded since the app started. Empty state until the first
/// message arrives.
class NotificationsScreen extends StatefulWidget {
  final L10n l10n;
  final FcmService fcm;

  /// Current language (true = Myanmar) — the shared AppBar's
  /// toggle needs it, and the toggle calls this back.
  final bool myanmar;
  final ValueChanged<bool> onLanguageChanged;

  const NotificationsScreen({
    required this.l10n,
    required this.fcm,
    required this.myanmar,
    required this.onLanguageChanged,
    super.key,
  });

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  // Opening this list does NOT clear badges (Gary 2026-12-19):
  // a notification is read only by entering that order's chat,
  // so with many chats the user can see which ones still need
  // attention. Viewing the Orders tab likewise clears nothing.

  L10n get l10n => LanguageScope.l10nOf(context, widget.l10n);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // The shared top bar stays visible (TrustPay + language,
      // blue back arrow) — the old title-only AppBar made the
      // bar disappear when this screen opened. The bell is
      // hidden here: it would push a duplicate of this screen.
      // The screen's own title is the header below.
      appBar: TpAppBar(
        l10n: l10n,
        myanmar: l10n.my,
        onLanguageChanged: widget.onLanguageChanged,
        showBell: false,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            children: [
              TpScreenHeader(
                  icon: Icons.notifications_outlined,
                  title: l10n('notifications')),
              Expanded(
                child: ValueListenableBuilder<List<RemoteMessage>>(
                  valueListenable: widget.fcm.messageHistory,
                  builder: (context, messages, _) {
                    if (messages.isEmpty) {
                      return _EmptyState(l10n: l10n);
                    }
                    return ListView.separated(
                      padding:
                          const EdgeInsets.fromLTRB(16, 12, 16, 16),
                      itemCount: messages.length,
                      separatorBuilder: (_, __) =>
                          const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final msg = messages[index];
                        // Sender is data-only: title/body travel
                        // in msg.data, not msg.notification.
                        final title = msg.notification?.title ??
                            (msg.data['title'] as String?) ??
                            l10n('notifications');
                        final body = msg.notification?.body ??
                            (msg.data['body'] as String?) ??
                            '';
                        final sent = msg.sentTime;
                        return _MessageCard(
                          l10n: l10n,
                          title: title,
                          body: body,
                          sent: sent == null ? null : _formatTime(sent),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// '2026-12-08 07:34' in local time — no intl dependency.
  String _formatTime(DateTime sent) {
    final t = sent.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} '
        '${two(t.hour)}:${two(t.minute)}';
  }
}

class _EmptyState extends StatelessWidget {
  final L10n l10n;
  const _EmptyState({required this.l10n});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: TpColors.blueLight,
                borderRadius: BorderRadius.circular(32),
              ),
              child: const Icon(Icons.notifications_none_outlined,
                  size: 32, color: TpColors.blue),
            ),
            const SizedBox(height: 12),
            Text(
              l10n('noNotifications'),
              style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  height: kMyLineHeight),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            Text(
              l10n('noNotificationsSub'),
              style: const TextStyle(
                  fontSize: 13,
                  color: TpColors.muted,
                  height: kMyLineHeight),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

/// One received message: tinted bell chip + title, body, time.
class _MessageCard extends StatelessWidget {
  final L10n l10n;
  final String title;
  final String body;
  final String? sent;

  const _MessageCard({
    required this.l10n,
    required this.title,
    required this.body,
    required this.sent,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: TpColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: TpColors.border),
      ),
      child: ListTile(
        leading: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: TpColors.blueLight,
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Icon(Icons.notifications_outlined,
              size: 18, color: TpColors.blue),
        ),
        title: Text(title,
            style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                height: kMyLineHeight)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (body.isNotEmpty)
              Text(body,
                  style: const TextStyle(
                      fontSize: 13, height: kMyLineHeight)),
            if (sent != null)
              Text(sent!,
                  style: const TextStyle(
                      fontSize: 12,
                      color: TpColors.muted,
                      height: kMyLineHeight)),
          ],
        ),
      ),
    );
  }
}
