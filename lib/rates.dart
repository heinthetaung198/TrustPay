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

/// How each currency is DISPLAYED on the rate card — in the round
/// amount people actually trade in that corridor, not "per 1 unit":
///   USD: per $1            (1 USD = 5,301 MMK)
///   THB: per 100,000 MMK   (100,000 MMK = ฿641 — "650 = တစ်သိန်း" style)
///   KRW: per ₩100,000      (₩100,000 = 402,100 MMK)
///   MYR: per RM 100        (RM 100 = 126,690 MMK)
///   SGD: per S$ 100        (S$ 100 = 409,400 MMK)
/// `factor` converts the per-unit rate: multiply, except THB where the
/// rate is inverted (MMK per THB -> THB per 100,000 MMK).
const Map<String, ({String base, String quote, double factor, bool invert})>
    kRateDisplay = {
  'USD': (base: '1 USD', quote: 'MMK', factor: 1, invert: false),
  'THB': (base: '100,000 MMK', quote: '฿', factor: 100000, invert: true),
  'KRW': (base: '₩100,000', quote: 'MMK', factor: 100000, invert: false),
  'MYR': (base: 'RM 100', quote: 'MMK', factor: 100, invert: false),
  'SGD': (base: 'S\$ 100', quote: 'MMK', factor: 100, invert: false),
};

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

  /// Display form, e.g. USD "5,301", THB "฿641", KRW "402,100".
  /// Whole numbers only — the familiar amounts are big enough that
  /// decimals add noise, not clarity.
  String get displayBuy => _displayValue(buy);
  String get displaySell => _displayValue(sell);

  String _displayValue(double perUnit) {
    final d = kRateDisplay[code];
    if (d == null) return buyText;
    final v = d.invert ? d.factor / perUnit : perUnit * d.factor;
    final text = v.toStringAsFixed(0).replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]},',
    );
    // THB quotes in baht (prefix); the rest quote in MMK (no suffix —
    // the row's base label already says what the number is in).
    return d.quote == '฿' ? '฿$text' : text;
  }

  /// Left-hand label of the row, e.g. "1 USD =", "100,000 MMK =".
  String get baseLabel => '${kRateDisplay[code]?.base ?? code} =';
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
