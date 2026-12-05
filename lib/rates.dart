import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Live street rates for the Home rate card.
///
/// The file is written once an hour by the GitHub Action
/// (.github/workflows/rates.yml) to the `rates` branch and read
/// live at startup — a rate change never needs an app rebuild.
/// On any failure (offline, bad file, timeout) the demo rates
/// below are shown instead and [LiveRates.isLive] is false.
const String kRatesUrl =
    'https://raw.githubusercontent.com/heinthetaung198/TrustPay/rates/rates.json';

/// Currency order on the rate card.
const List<String> kRateOrder = ['USD', 'THB', 'KRW', 'MYR', 'SGD'];

class CurrencyRate {
  final String code;
  final double buy;
  final double sell;
  final int decimals;

  const CurrencyRate({
    required this.code,
    required this.buy,
    required this.sell,
    required this.decimals,
  });

  String format(double value) {
    final fixed = value.toStringAsFixed(decimals);
    final parts = fixed.split('.');
    final intPart = parts[0].replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]},',
    );
    return parts.length > 1 ? '$intPart.${parts[1]}' : intPart;
  }

  String get buyText => format(buy);
  String get sellText => format(sell);
}

class LiveRates {
  final DateTime updatedAt;
  final List<CurrencyRate> rates;
  final bool isLive;

  const LiveRates({
    required this.updatedAt,
    required this.rates,
    required this.isLive,
  });
}

/// Demo fallback (same USD values the card showed before live rates).
/// Other currencies are derived from the demo USD rate with the
/// 2026-12-05 crosses, so the card never looks empty offline.
const List<CurrencyRate> demoRates = [
  CurrencyRate(code: 'USD', buy: 4500, sell: 4480, decimals: 0),
  CurrencyRate(code: 'THB', buy: 132.39, sell: 131.81, decimals: 2),
  CurrencyRate(code: 'KRW', buy: 3.412, sell: 3.397, decimals: 3),
  CurrencyRate(code: 'MYR', buy: 1075.0, sell: 1070.3, decimals: 1),
  CurrencyRate(code: 'SGD', buy: 3474.1, sell: 3458.6, decimals: 1),
];

Future<LiveRates> fetchLiveRates() async {
  try {
    final res = await http
        .get(Uri.parse(kRatesUrl))
        .timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) throw StateError('HTTP ${res.statusCode}');
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final ratesJson = data['rates'] as Map<String, dynamic>;
    final rates = <CurrencyRate>[];
    for (final code in kRateOrder) {
      final r = ratesJson[code] as Map<String, dynamic>?;
      if (r == null) continue;
      rates.add(CurrencyRate(
        code: code,
        buy: (r['buy'] as num).toDouble(),
        sell: (r['sell'] as num).toDouble(),
        decimals: (r['decimals'] as num).toInt(),
      ));
    }
    if (rates.isEmpty) throw StateError('no rates in file');
    return LiveRates(
      updatedAt: DateTime.parse(data['updated_at'] as String),
      rates: rates,
      isLive: true,
    );
  } catch (_) {
    return LiveRates(
      updatedAt: DateTime.now(),
      rates: demoRates,
      isLive: false,
    );
  }
}
