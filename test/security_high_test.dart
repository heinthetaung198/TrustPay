// Final audit High fixes: contact redirection screening,
// homoglyph scripts, live-rates validation.
import 'package:flutter_test/flutter_test.dart';
import 'package:trustpay/name_screening.dart';
import 'package:trustpay/rates.dart';

Map<String, dynamic> _rates({
  String updatedAt = '2026-12-20T00:00:00Z',
  num usdBuy = 5300,
  num usdSell = 5400,
}) =>
    {
      'updated_at': updatedAt,
      'rates': {
        'USD': {'buy': usdBuy, 'sell': usdSell, 'decimals': 0},
        'THB': {'buy': 157.0, 'sell': 159.0, 'decimals': 2},
        'KRW': {'buy': 3.9, 'sell': 4.0, 'decimals': 3},
        'MYR': {'buy': 1280.0, 'sell': 1300.0, 'decimals': 1},
        'SGD': {'buy': 4100.0, 'sell': 4150.0, 'decimals': 1},
      },
    };

void main() {
  group('contact redirection', () {
    test('spaced/dotted payment brands blocked in description', () {
      for (final t in [
        'K Pay လွှဲပါ',
        'K.Pay number here',
        'K\u200BPay',
        'Wave Pay accepted',
        't.me/seller123',
        'telegram မှာ ဆက်သွယ်ပါ',
        'call 09 123 456 789',
        '+95 9 8765 4321',
        'admin role included, followers 100000',
      ]) {
        expect(isImpersonatingListingDescription(t),
            t.contains('followers') ? isFalse : isTrue,
            reason: t);
      }
    });
    test('legit monetized description passes', () {
      expect(
          isImpersonatingListingDescription(
              'Monetized page, admin role included, 50k followers'),
          isFalse);
    });
  });

  group('homoglyph scripts', () {
    test('IPA/Cherokee admin reserved', () {
      expect(isReservedDisplayName('ɑdmin'), isTrue);
      expect(isReservedDisplayName('Ꭺdmin'), isTrue);
      expect(safeDisplayName('ɑdmin', fallback: 'Seller'), 'Seller');
      expect(isReservedDisplayName('Ko Aung'), isFalse);
      expect(isReservedDisplayName('အောင်အောင်'), isFalse);
    });
  });

  group('rates validation', () {
    final now = DateTime.utc(2026, 12, 20, 1);
    test('valid file parses live', () {
      expect(parseLiveRates(_rates(), now: now).isLive, isTrue);
    });
    test('future updated_at rejected', () {
      expect(
          () => parseLiveRates(
              _rates(updatedAt: '2027-01-01T00:00:00Z'), now: now),
          throwsStateError);
    });
    test('out of bounds / inverted rejected', () {
      expect(() => parseLiveRates(_rates(usdBuy: 100), now: now),
          throwsStateError);
      expect(
          () => parseLiveRates(_rates(usdBuy: 5400, usdSell: 5300),
              now: now),
          throwsStateError);
      expect(
          () => parseLiveRates(_rates(usdBuy: 4000, usdSell: 6000),
              now: now),
          throwsStateError);
    });
  });
}
