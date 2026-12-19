import 'app_badge_stub.dart'
    if (dart.library.html) 'app_badge_web.dart'
    as impl;

/// Sets the installed-PWA app-icon badge (Badging API:
/// navigator.setAppBadge / clearAppBadge) to [count]; 0 clears.
///
/// Support is partial and this is best-effort only: Chrome /
/// Edge on Android + desktop support it for installed PWAs;
/// Safari on iOS 16.4+ supports it for home-screen web apps
/// when notification permission is granted; Firefox and
/// in-browser (not installed) use do not show an icon badge.
/// Unsupported browsers silently no-op — the in-app Orders-tab
/// and bell badges are the guaranteed signal.
void setAppBadgeCount(int count) => impl.setAppBadgeCount(count);

/// Badge label: the count itself, capped at '99+' so the pill
/// never grows wider than the icon it sits on.
String formatBadgeCount(int count) => count > 99 ? '99+' : '$count';
