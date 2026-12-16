import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Web: window.open in a new tab so the installed PWA stays
/// open behind Telegram. Failures are swallowed — the caller
/// shows the instruction text either way.
void openExternalUrl(String url) {
  try {
    globalContext.callMethod('open'.toJS, url.toJS, '_blank'.toJS);
  } catch (_) {}
}
