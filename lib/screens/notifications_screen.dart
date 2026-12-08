import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';

import '../l10n.dart';
import '../services/fcm_service.dart';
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
class NotificationsScreen extends StatelessWidget {
  final L10n l10n;
  final FcmService fcm;

  const NotificationsScreen({
    required this.l10n,
    required this.fcm,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(l10n('notifications'))),
      body: ValueListenableBuilder<List<RemoteMessage>>(
        valueListenable: fcm.messageHistory,
        builder: (context, messages, _) {
          if (messages.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.notifications_none_outlined,
                        size: 48, color: TpColors.muted),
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
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            itemCount: messages.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final msg = messages[index];
              final title =
                  msg.notification?.title ?? l10n('notifications');
              final body = msg.notification?.body ?? '';
              final sent = msg.sentTime;
              return Card(
                margin: EdgeInsets.zero,
                elevation: 0,
                color: TpColors.card,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: TpColors.border),
                ),
                child: ListTile(
                  leading: const Icon(Icons.notifications_outlined,
                      size: 20, color: TpColors.blue),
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
                        Text(_formatTime(sent),
                            style: const TextStyle(
                                fontSize: 12,
                                color: TpColors.muted,
                                height: kMyLineHeight)),
                    ],
                  ),
                ),
              );
            },
          );
        },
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
