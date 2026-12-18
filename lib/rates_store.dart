import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'rates.dart';

/// Single source of truth for exchange rates across the app.
///
/// Starts with the demo fallback rates and swaps in the live file
/// (rates.json, refreshed hourly) as soon as it loads. Every screen
/// that shows a rate — Home card, Marketplace listings, the posting
/// form preview, Escrow totals — reads from here, so a merchant's
/// effective rate moves the moment our reference rate moves.
///
/// The live fetch is retried a few times: a cold first load
/// sometimes fails the first attempt (slow TLS / proxy stall),
/// and a single try used to leave the card on demo rates until
/// the user reloaded. The pause between tries is a cancellable
/// [Timer], so disposing the store (app closing, or a widget
/// test tearing the tree down) never leaves a pending timer
/// behind — a plain Future.delayed would, and widget tests
/// fail teardown when a timer is still pending.
class RatesStore extends ChangeNotifier {
  final http.Client? _client;
  final int _maxAttempts;
  final Duration _retryDelay;

  LiveRates _rates = LiveRates(
    updatedAt: DateTime.now(),
    rates: demoRates,
    isLive: false,
  );

  LiveRates get rates => _rates;

  CurrencyRate? rateFor(String code) => rateForCode(_rates.rates, code);

  /// Currencies whose reference mid moved >3% at the last live
  /// update (Gary 2026-12-18 guardrail): floating listings in
  /// these pause until the next update, so a noisy feed jump
  /// cannot silently reprice every agent. Demo -> first live is
  /// never a jump (only live -> live is compared).
  final Set<String> _jumpedCodes = {};
  Set<String> get jumpedCodes => Set.unmodifiable(_jumpedCodes);
  bool referenceJumped(String code) => _jumpedCodes.contains(code);

  /// Reference is stale when it is not live at all (demo
  /// fallback) or older than 2 hours — floating prices must not
  /// trade off an old reference.
  bool get referenceStale =>
      !_rates.isLive ||
      DateTime.now().difference(_rates.updatedAt) >
          const Duration(hours: 2);

  Timer? _retryTimer;
  Timer? _refreshTimer;
  bool _disposed = false;

  RatesStore({
    http.Client? client,
    int maxAttempts = 3,
    Duration retryDelay = const Duration(seconds: 1),
    LiveRates? initialRates,
  })  : _client = client,
        _maxAttempts = maxAttempts,
        _retryDelay = retryDelay {
    // Tests may seed rates; production always loads live.
    if (initialRates != null) {
      _rates = initialRates;
    } else {
      _load();
      // Rates refresh hourly server-side; re-fetch every 30 min
      // so a long-open app sees new references (and stale/jump
      // guardrails can engage and clear). Cancellable timer,
      // cancelled on dispose — no pending-timer test leaks.
      _refreshTimer =
          Timer.periodic(const Duration(minutes: 30), (_) => _load());
    }
  }

  Future<void> _load() async {
    for (var attempt = 1; attempt <= _maxAttempts; attempt++) {
      final live = await fetchLiveRates(client: _client);
      if (_disposed) return;
      if (live.isLive || attempt == _maxAttempts) {
        if (live.isLive && _rates.isLive) {
          _jumpedCodes
            ..clear()
            ..addAll(_jumpedBetween(_rates, live));
        } else if (live.isLive) {
          _jumpedCodes.clear();
        }
        _rates = live;
        notifyListeners();
        return;
      }
      await _pause(_retryDelay);
      if (_disposed) return;
    }
  }

  /// Cancellable pause between retries: a plain Future.delayed
  /// cannot be cancelled, so it would outlive the store.
  Future<void> _pause(Duration duration) {
    final completer = Completer<void>();
    _retryTimer = Timer(duration, () {
      if (!completer.isCompleted) completer.complete();
    });
    return completer.future;
  }

  /// Codes whose reference mid ((buy+sell)/2) moved >3%
  /// between two live snapshots.
  static Set<String> _jumpedBetween(LiveRates before, LiveRates after) {
    final out = <String>{};
    for (final next in after.rates) {
      final prev = rateForCode(before.rates, next.code);
      if (prev == null) continue;
      final prevMid = (prev.buy + prev.sell) / 2;
      final nextMid = (next.buy + next.sell) / 2;
      if (prevMid > 0 && (nextMid - prevMid).abs() / prevMid > 0.03) {
        out.add(next.code);
      }
    }
    return out;
  }

  @override
  void dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    _refreshTimer?.cancel();
    super.dispose();
  }
}
