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

/// Display spread calibration for every currency (indicative
/// retail spread).
///
/// Raw rates come from the USD street rate plus crosses, so
/// their buy/sell spreads are far narrower than what agents
/// actually quote. Gary directed widening ALL currencies on
/// 2026-12-18. Calibration at that day's raw rates:
///   THB raw buy 163.68 / sell 165.06 -> display ฿609 / ฿631
///     per 100,000 MMK (recalibrated 2027-01-02 against that
///     day's street-agent quotes A 607-610 / B 620-635, median
///     609/631; lakh figures are inverted, so Buy derives
///     from raw sell, Sell from raw buy — see displayBuyValue).
///     The Dec-18 factors (0.989/1.024) had drifted: the raw
///     cross mid sits ~12 baht below the THB corridor mid, so
///     Buy must be lifted (+0.5%), not cut, and Sell widened
///     +3.3% to reach the street spread. Cross-derived THB
///     cannot track the corridor to 1-2 baht forever — this
///     calibration needs rechecking against street quotes.
///   USD raw buy 5,367 / sell 5,434 -> display 5,330 / 5,430
///     (Gary's market screenshot buy 5,330 / sell 5,430).
///   KRW/MYR/SGD: no agent quote known, so indicative factors
///     widen each to a ~3.3% retail spread (buy x0.99,
///     sell x1.01).
/// Display layer only — raw rates and agent listing prices are
/// never adjusted. The displayed figures are also the floating
/// pricing reference bases (see referenceSellPriceValue /
/// referenceBuyPriceValue), so floating listings track the
/// same agent-like levels the card shows.
const Map<String, ({double buy, double sell})> kDisplaySpreadFactors = {
  'USD': (buy: 0.9931, sell: 0.9993),
  'THB': (buy: 1.005, sell: 1.033),
  'KRW': (buy: 0.99, sell: 1.01),
  'MYR': (buy: 0.99, sell: 1.01),
  'SGD': (buy: 0.99, sell: 1.01),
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

  /// Display form, e.g. USD "5,301", THB "฿620", KRW "4.020".
  /// Per-unit rows keep their own decimals; the THB lakh figure is a
  /// whole number — decimals there add noise, not clarity.
  ///
  /// THB is inverted (baht per 100,000 MMK), so the labels flip
  /// with the unit: "Buy" is the baht a user RECEIVES for
  /// 100,000 MMK, which comes from the raw SELL rate
  /// (100,000 / sell), and "Sell" is the baht a user GIVES for
  /// 100,000 MMK, from the raw BUY rate (100,000 / buy).
  /// Without the flip the card showed Buy ฿635 / Sell ฿627,
  /// backwards against agent quotes of Buy ฿620 / Sell ฿650.
  /// Every currency then gets the indicative retail spread
  /// calibration above (buy factor < 1, sell factor > 1 for
  /// per-unit currencies; THB's lakh factors widen the same
  /// way in baht terms).
  String get displayBuy => formatDisplay(displayBuyValue);
  String get displaySell => formatDisplay(displaySellValue);

  /// Numeric display values behind [displayBuy] / [displaySell].
  double get displayBuyValue =>
      _displayNumber(code == 'THB' ? sell : buy) *
      (kDisplaySpreadFactors[code]?.buy ?? 1);
  double get displaySellValue =>
      _displayNumber(code == 'THB' ? buy : sell) *
      (kDisplaySpreadFactors[code]?.sell ?? 1);

  /// Reference hint for an agent's own SELL price field (the
  /// price at which the agent sells foreign currency to a user).
  /// Per-unit currencies hint the displayed Sell figure; THB
  /// lakh hints the displayed Buy figure, because an agent's
  /// THB sellPrice is the baht a buyer receives per 100,000
  /// MMK (฿620-style).
  String get referenceSellPriceHint =>
      code == 'THB' ? displayBuy : displaySell;

  /// Numeric reference base for an agent's SELL price (floating
  /// pricing): THB lakh = displayBuy (฿620-style, baht the buyer
  /// receives per 100,000 MMK); per-unit = displaySell.
  double get referenceSellPriceValue =>
      code == 'THB' ? displayBuyValue : displaySellValue;

  /// Reference hint for an agent's own BUY price field (the
  /// price at which the agent buys foreign currency from a
  /// user). Per-unit currencies hint the displayed Buy figure;
  /// THB lakh hints the displayed Sell figure, because an
  /// agent's THB buyPrice is the baht a seller gives per
  /// 100,000 MMK (฿650-style).
  String get referenceBuyPriceHint =>
      code == 'THB' ? displaySell : displayBuy;

  /// Numeric reference base for an agent's BUY price (floating
  /// pricing): THB lakh = displaySell (฿650-style, baht the
  /// seller gives per 100,000 MMK); per-unit = displayBuy.
  double get referenceBuyPriceValue =>
      code == 'THB' ? displaySellValue : displayBuyValue;

  /// Display value with its unit, e.g. USD "5,263 MMK", THB "฿641".
  /// The THB row quotes in baht — its MMK is in the row label
  /// ("100,000 MMK ="), so no suffix there.
  String get displayBuyWithUnit =>
      code == 'THB' ? displayBuy : '$displayBuy MMK';
  String get displaySellWithUnit =>
      code == 'THB' ? displaySell : '$displaySell MMK';

  double _displayNumber(double perUnit) {
    final d = kRateDisplay[code];
    if (d == null) return perUnit;
    return d.invert ? d.factor / perUnit : perUnit * d.factor;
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

/// Margin % implied by an agent-entered [price] vs [reference]
/// (floating form: agent types a price, app stores the margin).
double marginPctForPrice(double price, double reference) =>
    (price / reference - 1) * 100;

/// Price implied by [marginPct] vs [reference] (inverse of
/// [marginPctForPrice]; round-trips within rounding).
double priceForMargin(double marginPct, double reference) =>
    reference * (1 + marginPct / 100);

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
    return parseLiveRates(data);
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

/// Sane per-unit bounds (final audit High): a corrupted or
/// tampered rates file must not reprice floating listings.
/// Wide enough for real moves, narrow enough to reject
/// garbage (0, negative, 10x typos).
const Map<String, ({double min, double max})> kRateBounds = {
  'USD': (min: 3000, max: 9000),
  'THB': (min: 80, max: 300),
  'KRW': (min: 1, max: 10),
  'MYR': (min: 500, max: 2500),
  'SGD': (min: 2000, max: 7000),
};

/// Validates a decoded rates file. Throws on: missing
/// currency, non-finite/out-of-bounds buy/sell, inverted or
/// >20% spread, decimals outside 0-4, updated_at in the
/// future (>15 min clock skew — a future date would defeat
/// the stale check forever). Caller falls back to demo
/// (floating listings pause on non-live reference).
LiveRates parseLiveRates(Map<String, dynamic> data, {DateTime? now}) {
  final ratesJson = data['rates'] as Map<String, dynamic>;
  final rates = <CurrencyRate>[];
  for (final code in kRateOrder) {
    final r = ratesJson[code] as Map<String, dynamic>?;
    if (r == null) throw StateError('missing $code rate');
    final buy = (r['buy'] as num).toDouble();
    final sell = (r['sell'] as num).toDouble();
    final decimals = (r['decimals'] as num).toInt();
    final b = kRateBounds[code]!;
    if (!buy.isFinite || !sell.isFinite ||
        buy < b.min || buy > b.max ||
        sell < b.min || sell > b.max) {
      throw StateError('$code rate out of bounds');
    }
    if (sell < buy || (sell - buy) / buy > 0.20) {
      throw StateError('$code spread invalid');
    }
    if (decimals < 0 || decimals > 4) {
      throw StateError('$code decimals invalid');
    }
    rates.add(CurrencyRate(
        code: code, buy: buy, sell: sell, decimals: decimals));
  }
  final updatedAt = DateTime.parse(data['updated_at'] as String);
  final reference = now ?? DateTime.now();
  if (updatedAt.isAfter(reference.add(const Duration(minutes: 15)))) {
    throw StateError('rates updated_at in future');
  }
  return LiveRates(updatedAt: updatedAt, rates: rates, isLive: true);
}
