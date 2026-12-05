import 'package:flutter/foundation.dart';

import 'rates.dart';

/// Single source of truth for exchange rates across the app.
///
/// Starts with the demo fallback rates and swaps in the live file
/// (rates.json, refreshed hourly) as soon as it loads. Every screen
/// that shows a rate — Home card, Marketplace listings, the posting
/// form preview, Escrow totals — reads from here, so a merchant's
/// effective rate moves the moment our reference rate moves.
class RatesStore extends ChangeNotifier {
  LiveRates _rates = LiveRates(
    updatedAt: DateTime.now(),
    rates: demoRates,
    isLive: false,
  );

  LiveRates get rates => _rates;

  CurrencyRate? rateFor(String code) => rateForCode(_rates.rates, code);

  RatesStore() {
    _load();
  }

  Future<void> _load() async {
    final live = await fetchLiveRates();
    _rates = live;
    notifyListeners();
  }
}
