import 'open_url_stub.dart'
    if (dart.library.html) 'open_url_web.dart' as impl;

/// Opens [url] in a new browser tab (web). No-op elsewhere;
/// TrustPay ships as a web PWA, where this is how the
/// Telegram connect link is handed to the Telegram app/web.
void openExternalUrl(String url) => impl.openExternalUrl(url);
