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

  Timer? _retryTimer;
  bool _disposed = false;

  RatesStore({
    http.Client? client,
    int maxAttempts = 3,
    Duration retryDelay = const Duration(seconds: 1),
  })  : _client = client,
        _maxAttempts = maxAttempts,
        _retryDelay = retryDelay {
    _load();
  }

  Future<void> _load() async {
    for (var attempt = 1; attempt <= _maxAttempts; attempt++) {
      final live = await fetchLiveRates(client: _client);
      if (_disposed) return;
      if (live.isLive || attempt == _maxAttempts) {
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

  @override
  void dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    super.dispose();
  }
}
