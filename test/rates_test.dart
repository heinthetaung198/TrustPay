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
