import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Web implementation: a short two-note WebAudio chime plus
/// a vibration buzz, for foreground push notifications.
///
/// Browsers block audio that was never unlocked by a user
/// gesture, so [primeNotificationSound] creates/resumes the
/// AudioContext on the first pointer interaction; a chime
/// attempted before that simply stays silent (the banner
/// still shows). Every step is guarded — audio must never
/// break the app.

JSObject? _audioContext;
bool _primed = false;

JSObject? _context() {
  if (_audioContext != null) return _audioContext;
  try {
    final ctor = globalContext.getProperty('AudioContext'.toJS) ??
        globalContext.getProperty('webkitAudioContext'.toJS);
    if (ctor == null) return null;
    _audioContext = (ctor as JSFunction).callAsConstructor<JSObject>();
    return _audioContext;
  } catch (_) {
    return null;
  }
}

void _resume(JSObject ctx) {
  try {
    if (ctx.getProperty('state'.toJS)?.dartify() == 'suspended') {
      ctx.callMethod('resume'.toJS);
    }
  } catch (_) {
    // Autoplay policy may keep it suspended; stay silent.
  }
}

void primeNotificationSound() {
  if (_primed) return;
  _primed = true;
  try {
    late final JSFunction listener;
    listener = ((JSAny? _) {
      final ctx = _context();
      if (ctx != null) _resume(ctx);
      try {
        globalContext.callMethod(
            'removeEventListener'.toJS, 'pointerdown'.toJS, listener);
      } catch (_) {}
    }).toJS;
    globalContext
        .callMethod('addEventListener'.toJS, 'pointerdown'.toJS, listener);
  } catch (_) {
    // No listener, no unlock — chime may stay silent.
  }
}

void _vibrate() {
  try {
    final navigator =
        globalContext.getProperty('navigator'.toJS) as JSObject?;
    navigator?.callMethod('vibrate'.toJS, [200, 100, 200].jsify());
  } catch (_) {
    // Vibration unsupported/blocked: ignore.
  }
}

/// One sine note with a soft attack/decay envelope.
void _note(JSObject ctx, double frequency, double startAt, double seconds) {
  final osc = ctx.callMethod('createOscillator'.toJS) as JSObject;
  final gain = ctx.callMethod('createGain'.toJS) as JSObject;
  osc.setProperty('type'.toJS, 'sine'.toJS);
  (osc.getProperty('frequency'.toJS) as JSObject)
      .setProperty('value'.toJS, frequency.toJS);
  final gainParam = gain.getProperty('gain'.toJS) as JSObject;
  gainParam.callMethod('setValueAtTime'.toJS, 0.0001.toJS, startAt.toJS);
  gainParam.callMethod('exponentialRampToValueAtTime'.toJS, 0.18.toJS,
      (startAt + 0.02).toJS);
  gainParam.callMethod('exponentialRampToValueAtTime'.toJS, 0.0001.toJS,
      (startAt + seconds).toJS);
  osc.callMethod('connect'.toJS, gain);
  gain.callMethod('connect'.toJS, ctx.getProperty('destination'.toJS));
  osc.callMethod('start'.toJS, startAt.toJS);
  osc.callMethod('stop'.toJS, (startAt + seconds + 0.05).toJS);
}

void playNotificationSound() {
  _vibrate();
  try {
    final ctx = _context();
    if (ctx == null) return;
    _resume(ctx);
    final now =
        (ctx.getProperty('currentTime'.toJS)?.dartify() as num?)?.toDouble() ??
            0;
    // Pleasant two-note ding (A5 -> E6), about half a second.
    _note(ctx, 880, now, 0.25);
    _note(ctx, 1318.5, now + 0.15, 0.35);
  } catch (_) {
    // Blocked/unsupported audio: banner still shows.
  }
}
