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

/// How each currency is DISPLAYED on the rate card.
/// Only THB uses the round "lakh" amount people actually trade in
/// ("650 = တစ်သိန်း" style) — every other currency is shown per 1 unit,
/// like USD:
///   USD: per $1            (1 USD = 5,301 MMK)
///   THB: per 100,000 MMK   (100,000 MMK = ฿641)
///   KRW: per 1 KRW         (1 KRW = 4.020 MMK)
///   MYR: per 1 MYR         (1 MYR = 1,266.4 MMK)
///   SGD: per 1 SGD         (1 SGD = 4,092.4 MMK)
/// `factor` converts the per-unit rate: multiply, except THB where the
/// rate is inverted (MMK per THB -> THB per 100,000 MMK).
const Map<String, ({String base, String quote, double factor, bool invert})>
    kRateDisplay = {
  'USD': (base: '1 USD', quote: 'MMK', factor: 1, invert: false),
  'THB': (base: '100,000 MMK', quote: '฿', factor: 100000, invert: true),
  'KRW': (base: '1 KRW', quote: 'MMK', factor: 1, invert: false),
  'MYR': (base: '1 MYR', quote: 'MMK', factor: 1, invert: false),
  'SGD': (base: '1 SGD', quote: 'MMK', factor: 1, invert: false),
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

  String format(double value) => _formatWith(value, decimals);

  String _formatWith(double value, int dec) {
    final fixed = value.toStringAsFixed(dec);
    final parts = fixed.split('.');
    final intPart = parts[0].replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]},',
    );
    return parts.length > 1 ? '$intPart.${parts[1]}' : intPart;
  }

  String get buyText => format(buy);
  String get sellText => format(sell);

  /// Display form, e.g. USD "5,301", THB "฿641", KRW "4.020".
  /// Per-unit rows keep their own decimals; the THB lakh figure is a
  /// whole number — decimals there add noise, not clarity.
  String get displayBuy => _displayValue(buy);
  String get displaySell => _displayValue(sell);

  /// Display value with its unit, e.g. USD "5,263 MMK", THB "฿641".
  /// The THB row quotes in baht — its MMK is in the row label
  /// ("100,000 MMK ="), so no suffix there.
  String get displayBuyWithUnit =>
      code == 'THB' ? displayBuy : '$displayBuy MMK';
  String get displaySellWithUnit =>
      code == 'THB' ? displaySell : '$displaySell MMK';

  String _displayValue(double perUnit) {
    final d = kRateDisplay[code];
    if (d == null) return buyText;
    final v = d.invert ? d.factor / perUnit : perUnit * d.factor;
    return formatDisplay(v);
  }

  /// Formats an already-converted display number the same way the
  /// rate card does (THB: whole baht with ฿ prefix, others: decimals).
  String formatDisplay(double displayValue) {
    final d = kRateDisplay[code];
    if (d == null) return format(displayValue);
    final text = _formatWith(displayValue, d.invert ? 0 : decimals);
    // THB quotes in baht (prefix); the rest quote in MMK (no suffix —
    // the row's base label already says what the number is in).
    return d.quote == '฿' ? '฿$text' : text;
  }

  /// Left-hand label of the row, e.g. "1 USD =", "100,000 MMK =".
  String get baseLabel => '${kRateDisplay[code]?.base ?? code} =';
}

/// MMK per 1 unit of foreign currency for a display value.
/// (THB inverts back: baht per 100,000 MMK -> MMK per ฿1.)
double mmkPerUnit(String code, double displayValue) {
  final d = kRateDisplay[code];
  if (d != null && d.invert) return d.factor / displayValue;
  return displayValue;
}

/// "1 USD = 5,359 MMK" / "100,000 MMK = ฿646" style text for an
/// agent's own stored price (display unit).
String priceRateText(CurrencyRate rate, double displayValue) {
  final value = rate.formatDisplay(displayValue);
  final suffix = rate.code == 'THB' ? '' : ' MMK';
  return '${rate.baseLabel} $value$suffix';
}

/// Unit label for an agent's own price field, e.g. USD "MMK per $1",
/// THB "baht per 100,000 MMK", KRW "MMK per 1 KRW".
String priceUnit(String code) => switch (code) {
      'USD' => 'MMK per \$1',
      'THB' => 'baht per 100,000 MMK',
      'KRW' => 'MMK per 1 KRW',
      'MYR' => 'MMK per 1 MYR',
      'SGD' => 'MMK per 1 SGD',
      _ => 'MMK per 1 $code',
    };

/// Finds the rate for [code] in [rates], or null if absent.
CurrencyRate? rateForCode(List<CurrencyRate> rates, String code) {
  for (final r in rates) {
    if (r.code == code) return r;
  }
  return null;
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

/// Fetches the live street rates ONCE. [client] is injectable
/// for tests. On any failure (offline, bad file, timeout) the
/// demo rates are returned and [LiveRates.isLive] is false.
/// Callers that want another try retry this — see [RatesStore],
/// which retries a few times before settling on the fallback
/// (a cold first load sometimes fails the first attempt).
Future<LiveRates> fetchLiveRates({http.Client? client}) async {
  final ownedClient = client == null;
  final httpClient = client ?? http.Client();
  try {
    final res = await httpClient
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
  } finally {
    if (ownedClient) httpClient.close();
  }
}
