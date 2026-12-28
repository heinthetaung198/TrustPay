import 'package:flutter/material.dart';

import 'widgets.dart';

/// In-app banner for a foreground FCM notification.
///
/// Background messages are shown by the service worker
/// (web/firebase-messaging-sw.js), but while the app is open the
/// worker does not fire — messages arrive on
/// FcmService.foregroundMessages / FcmService.lastMessage instead.
/// Before this banner existed nothing on screen listened to either,
/// so a foreground notification was silently swallowed. The app
/// shell (main.dart) shows this banner whenever a foreground
/// message arrives, on any tab.
class ForegroundNotificationBanner extends StatelessWidget {
  /// Notification title (already resolved from the message,
  /// falling back to data['title'] / 'TrustPay').
  final String title;

  /// Notification body (already resolved from the message,
  /// falling back to data['body'] / '').
  final String body;

  /// Tapping the banner: navigate when the message carries a
  /// valid in-app data.url, otherwise just dismiss.
  final VoidCallback onTap;

  /// Close button / swipe dismiss.
  final VoidCallback onDismiss;

  const ForegroundNotificationBanner({
    super.key,
    required this.title,
    required this.body,
    required this.onTap,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    return Dismissible(
      // Swipe up to dismiss; the banner is an overlay, not inside
      // a scrollable, so a vertical dismiss cannot conflict with
      // list scrolling.
      key: ValueKey('$title|$body'),
      direction: DismissDirection.up,
      onDismissed: (_) => onDismiss(),
      child: Material(
        elevation: 4,
        // Dark box (near-black) with white text — Gary's call
        // 2026-12-07: the white box rendered white-on-white on his
        // phone, so the banner is dark now. Keep the blue left
        // accent as the brand mark.
        color: TpColors.text,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: const BoxDecoration(
              border: Border(
                left: BorderSide(color: TpColors.blue, width: 4),
              ),
            ),
            padding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(Icons.notifications,
                      size: 20, color: Colors.white),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          height: kMyLineHeight,
                        ),
                      ),
                      if (body.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          body,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            color: Colors.white70,
                            height: kMyLineHeight,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                InkWell(
                  onTap: onDismiss,
                  borderRadius: BorderRadius.circular(16),
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.close,
                        size: 18, color: Colors.white70),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Maps a notification data.url (e.g. '/#/escrow', the value the
/// service worker uses for background taps) to the bottom-nav tab
/// index, or null when it is not a valid in-app route. The app has
/// no router — tabs are an IndexedStack — so only these known
/// fragments navigate; anything else (external URL, unknown
/// fragment) returns null and tapping the banner just dismisses it.
/// Support / agent / dashboard links go to the Profile tab (3):
/// Support lives in Profile → Help & Support (Gary 2026-12-21,
/// no Support bottom tab) and agent actions live in Profile.
int? tabIndexForNotificationUrl(String? url) {
  if (url == null) return null;
  final u = url.trim().toLowerCase();
  if (u.isEmpty) return null;
  if (u.contains('escrow') || u.contains('orders')) return 2;
  if (u.contains('marketplace')) return 1;
  if (u.contains('boost')) return 3;
  if (u.contains('support')) return 3;
  if (u.contains('profile')) return 3;
  if (u.contains('agent') || u.contains('dashboard')) return 3;
  if (u == '/' || u == '/#/home' || u.contains('home')) return 0;
  return null;
}
