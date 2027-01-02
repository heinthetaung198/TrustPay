import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:trustpay/rates.dart';
import 'package:trustpay/rates_store.dart';

/// Minimal live-rates file, as written by the hourly fetch job.
const Map<String, dynamic> _ratesJson = {
  'updated_at': '2026-12-06T10:00:00Z',
  'rates': {
    'USD': {'buy': 5230, 'sell': 5315, 'decimals': 0},
    'THB': {'buy': 152.0, 'sell': 154.0, 'decimals': 2},
    'KRW': {'buy': 3.96, 'sell': 4.03, 'decimals': 3},
    'MYR': {'buy': 1248.0, 'sell': 1270.0, 'decimals': 1},
    'SGD': {'buy': 4032.0, 'sell': 4103.0, 'decimals': 1},
  },
};

/// Waits (real time — these are plain tests, no fake clock)
/// until [condition] holds, or fails after 5 seconds.
Future<void> _waitUntil(bool Function() condition) async {
  final stopwatch = Stopwatch()..start();
  while (!condition()) {
    if (stopwatch.elapsed > const Duration(seconds: 5)) {
      throw StateError('timed out waiting for condition');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  group('display spread calibration, all currencies', () {
    // Street-agent quotes 2027-01-02: A (kyat->baht) 607-610,
    // B (baht->kyat) 620-635 per 100,000 MMK, median 609/631,
    // against raw cross buy 163.68 / sell 165.06 (live rates
    // file 2027-01-02 10:29 UTC). Gary: display must differ
    // from street by at most 1-2 baht.
    const thb = CurrencyRate(
      code: 'THB',
      buy: 163.68,
      sell: 165.06,
      decimals: 2,
    );

    test('Buy comes from raw sell, Sell from raw buy, street-calibrated',
        () {
      // 100,000 / 165.06 = 605.8 -> x1.005 = 608.9 -> ฿609.
      expect(thb.displayBuy, '฿609');
      // 100,000 / 163.68 = 610.9 -> x1.033 = 631.1 -> ฿631.
      expect(thb.displaySell, '฿631');
      expect(thb.displayBuyValue, lessThan(thb.displaySellValue));
      expect(thb.displayBuyWithUnit, '฿609');
      expect(thb.displaySellWithUnit, '฿631');
    });

    test('listing-form hints match agent price semantics', () {
      // Agent sellPrice = baht buyer receives per lakh (Buy side).
      expect(thb.referenceSellPriceHint, '฿609');
      // Agent buyPrice = baht seller gives per lakh (Sell side).
      expect(thb.referenceBuyPriceHint, '฿631');
    });

    test('USD calibrated to Gary market screenshot 5,330/5,430', () {
      // Raw 2026-12-18 10:30 Bangkok buy 5,367 / sell 5,434;
      // Gary's market screenshot buy 5,330 / sell 5,430.
      const usd = CurrencyRate(
        code: 'USD',
        buy: 5367,
        sell: 5434,
        decimals: 0,
      );
      expect(usd.displayBuy, '5,330');
      expect(usd.displaySell, '5,430');
      // Agent sell base = displaySell, agent buy base =
      // displayBuy (per-unit semantics); hints match.
      expect(usd.referenceSellPriceHint, '5,430');
      expect(usd.referenceBuyPriceHint, '5,330');
      expect(usd.referenceSellPriceValue, closeTo(5430, 1));
      expect(usd.referenceBuyPriceValue, closeTo(5330, 1));
    });

    test('KRW/MYR/SGD widened to ~3.3% retail spread', () {
      // Raw 2026-12-18 10:30 Bangkok; indicative x0.99 / x1.01.
      const krw = CurrencyRate(
        code: 'KRW',
        buy: 3.996,
        sell: 4.046,
        decimals: 3,
      );
      expect(krw.displayBuy, '3.956');
      expect(krw.displaySell, '4.086');
      expect(krw.referenceSellPriceHint, '4.086');
      expect(krw.referenceBuyPriceHint, '3.956');

      const myr = CurrencyRate(
        code: 'MYR',
        buy: 1283.3,
        sell: 1299.3,
        decimals: 1,
      );
      expect(myr.displayBuy, '1,270.5');
      expect(myr.displaySell, '1,312.3');
      expect(myr.referenceSellPriceHint, '1,312.3');
      expect(myr.referenceBuyPriceHint, '1,270.5');

      const sgd = CurrencyRate(
        code: 'SGD',
        buy: 4122.4,
        sell: 4173.9,
        decimals: 1,
      );
      expect(sgd.displayBuy, '4,081.2');
      expect(sgd.displaySell, '4,215.6');
      expect(sgd.referenceSellPriceHint, '4,215.6');
      expect(sgd.referenceBuyPriceHint, '4,081.2');

      for (final r in [krw, myr, sgd]) {
        final spread =
            (r.displaySellValue - r.displayBuyValue) / r.displayBuyValue;
        expect(spread, greaterThan(0.03));
        expect(r.displayBuyValue, lessThan(r.displaySellValue));
      }
    });
  });

  group('fetchLiveRates (single attempt)', () {
    test('succeeds on the first attempt', () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        return http.Response(jsonEncode(_ratesJson), 200);
      });
      final live = await fetchLiveRates(client: client);
      expect(calls, 1);
      expect(live.isLive, isTrue);
      expect(rateForCode(live.rates, 'USD')?.sell, 5315);
    });

    test('returns demo rates when the fetch fails', () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        throw http.ClientException('connection failed');
      });
      final live = await fetchLiveRates(client: client);
      expect(calls, 1);
      expect(live.isLive, isFalse);
      expect(live.rates, demoRates);
    });

    test('returns demo rates on a non-200 response', () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        return http.Response('not found', 404);
      });
      final live = await fetchLiveRates(client: client);
      expect(calls, 1);
      expect(live.isLive, isFalse);
      expect(live.rates, demoRates);
    });
  });

  group('RatesStore retry', () {
    test('retries after failures and swaps in live rates', () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        // Cold first load: the first two attempts fail, the
        // third succeeds — the card must show live rates.
        if (calls < 3) throw http.ClientException('connection failed');
        return http.Response(jsonEncode(_ratesJson), 200);
      });
      final store = RatesStore(client: client, retryDelay: Duration.zero);
      expect(store.rates.isLive, isFalse); // starts on demo
      await _waitUntil(() => store.rates.isLive);
      expect(calls, 3);
      expect(rateForCode(store.rates.rates, 'USD')?.buy, 5230);
      expect(rateForCode(store.rates.rates, 'THB')?.sell, 154.0);
      store.dispose();
    });

    test('falls back to demo rates after all retries fail', () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        throw http.ClientException('connection failed');
      });
      final store = RatesStore(client: client, retryDelay: Duration.zero);
      await _waitUntil(() => calls >= 3);
      // Let the final assignment land.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(store.rates.isLive, isFalse);
      expect(store.rates.rates, demoRates);
      store.dispose();
    });

    test('succeeds on the first attempt without retrying', () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        return http.Response(jsonEncode(_ratesJson), 200);
      });
      final store = RatesStore(client: client, retryDelay: Duration.zero);
      await _waitUntil(() => store.rates.isLive);
      expect(calls, 1);
      store.dispose();
    });

    test('dispose cancels a pending retry', () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        throw http.ClientException('connection failed');
      });
      final store = RatesStore(
        client: client,
        retryDelay: const Duration(milliseconds: 50),
      );
      await _waitUntil(() => calls >= 1);
      store.dispose();
      // Past the retry delay: a live timer would have fired a
      // second attempt by now. Cancelled means calls stays 1.
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(calls, 1);
    });
  });
}
