// Client-side security fixes (audit 2026-12-19, area C):
// H1 server timestamps in every model map, C4 chat isSystem
// forced false, H4 reserved display names, M3 imageUrl sanity.
// Pure unit tests — no Firebase, no widgets.

import 'package:cloud_firestore/cloud_firestore.dart' hide Order;
import 'package:flutter_test/flutter_test.dart';
import 'package:trustpay/data.dart';
import 'package:trustpay/name_screening.dart';
import 'package:trustpay/services/account_listings_service.dart';
import 'package:trustpay/services/listings_service.dart';

void main() {
  final createdAt = DateTime.utc(2026, 12, 20);

  Listing listing({String agentName = 'Ko Zaw'}) => Listing(
    id: 'l1',
    agentId: 'agent1',
    agentName: agentName,
    currency: 'USD',
    sellPrice: 5359,
    buyPrice: 5253,
    minAmount: 10,
    maxAmount: 1000,
    createdAt: createdAt,
  );

  AccountListing account({
    String sellerName = 'Ko Zaw',
    String imageUrl = '',
  }) => AccountListing(
    id: 'a1',
    sellerId: 'seller1',
    sellerName: sellerName,
    category: 'game',
    platform: 'Mobile Legends',
    title: 'Mythic account',
    description: 'Clean bind.',
    priceMmk: 150000,
    imageUrl: imageUrl,
    createdAt: createdAt,
  );

  group('H1: model maps write server timestamps only', () {
    test('listing / order / account / application / chat', () {
      final order = Order(
        listing: listing(),
        direction: 'buy',
        amount: 10,
        payMmk: 54126,
        id: 'o1',
        buyerId: 'buyer1',
        agentId: 'agent1',
        createdAt: createdAt, // local clock must not be written
      );
      final app = AgentApplication(
        applicantId: 'u1',
        name: 'Aung',
        contact: '@aung',
        currencies: const ['USD'],
        createdAt: createdAt,
        decidedAt: createdAt,
      );
      const msg = ChatMessage(
        'hi',
        false,
        '12:00',
        senderId: 'buyer1',
        senderRole: 'buyer',
        senderName: 'Buyer',
        isSystem: true,
      );
      for (final map in [
        listing().toMap(),
        order.toMap(),
        account().toMap(),
        app.toMap(),
        msg.toMap(),
      ]) {
        expect(map['createdAt'], isA<FieldValue>(), reason: '$map');
      }
      expect(listing().toMap()['updatedAt'], isA<FieldValue>());
      expect(order.toMap()['updatedAt'], isA<FieldValue>());
      expect(account().toMap()['updatedAt'], isA<FieldValue>());
      expect(app.toMap()['updatedAt'], isA<FieldValue>());
      expect(app.toMap()['decidedAt'], isA<FieldValue>());
    });

    test('C4: chat toMap forces isSystem false', () {
      const forged = ChatMessage(
        'Send KPay to 09…',
        false,
        '',
        senderId: 'buyer1',
        senderRole: 'buyer',
        senderName: 'Admin Gary',
        isSystem: true,
      );
      expect(forged.toMap()['isSystem'], isFalse);
    });
  });

  group('H4: reserved display names', () {
    test('impersonation variants are reserved', () {
      for (final name in [
        'Admin Gary',
        'admin',
        'A d m i n',
        '4dm1n',
        'TrustPay Official',
        'trustpay_support',
        'Escrow Team',
        'Official Agent',
        'အက်ဒမင် Gary',
        'see www.example.com',
        'x' * 61,
      ]) {
        expect(isReservedDisplayName(name), isTrue, reason: name);
      }
    });

    test('ordinary names pass, including Gary alone', () {
      for (final name in [
        'Ko Zaw',
        'Gary',
        'Ma Thida',
        'Aung Khant',
        'အောင်ခန့်',
        '',
      ]) {
        expect(isReservedDisplayName(name), isFalse, reason: name);
      }
    });

    test('safeDisplayName falls back for reserved/empty', () {
      expect(safeDisplayName('Admin Gary', fallback: 'Buyer'), 'Buyer');
      expect(safeDisplayName(null, fallback: 'Buyer'), 'Buyer');
      expect(safeDisplayName('  Ko Zaw ', fallback: 'Buyer'), 'Ko Zaw');
    });

    test('ownDisplayName: displayName ?? email ?? label (rules sync)',
        () {
      // Exactly what firestore.rules isOwnName accepts.
      expect(
          ownDisplayName(
              displayName: 'Ko Zaw',
              email: 'ko@example.com',
              fallback: 'Agent'),
          'Ko Zaw');
      expect(
          ownDisplayName(
              displayName: null,
              email: 'ko@example.com',
              fallback: 'Agent'),
          'ko@example.com');
      expect(
          ownDisplayName(
              displayName: 'Admin Gary',
              email: 'ko@example.com',
              fallback: 'Seller'),
          'ko@example.com');
      expect(
          ownDisplayName(
              displayName: 'x' * 61,
              email: 'ko@example.com',
              fallback: 'Buyer'),
          'ko@example.com');
      expect(ownDisplayName(fallback: 'Seller'), 'Seller');
      expect(
          ownDisplayName(
              displayName: 'Admin Gary',
              email: 'admin@example.com',
              fallback: 'Buyer'),
          'Buyer');
      // Never a localized fallback from this helper's callers.
      expect(ownDisplayName(displayName: '', email: '', fallback: 'Agent'),
          'Agent');
    });

    test('listing validation rejects reserved agentName, admin exempt', () {
      bool ok(Listing l, {bool admin = false}) =>
          ListingsService.canCreateListing(
            listing: l,
            uid: 'agent1',
            isAgent: !admin,
            isAdmin: admin,
          );
      expect(ok(listing(agentName: 'Admin Gary')), isFalse);
      expect(ok(listing(agentName: 'TrustPay Official')), isFalse);
      expect(ok(listing()), isTrue);
      expect(ok(listing(agentName: 'Admin Gary'), admin: true), isTrue);
    });

    test('account validation rejects reserved sellerName', () {
      expect(
        FirestoreAccountListingsService.isValidListing(
          account(sellerName: 'Admin Gary'),
        ),
        isFalse,
      );
      expect(FirestoreAccountListingsService.isValidListing(account()), isTrue);
    });
  });

  group('M3: imageUrl sanity', () {
    bool ok(String url) => FirestoreAccountListingsService.isValidImageUrl(url);

    test('empty and normal https image hosts pass', () {
      expect(ok(''), isTrue);
      expect(ok('https://i.imgur.com/abc123.png'), isTrue);
      expect(ok('https://cdn.example.co.uk/img/x.jpg?w=640'), isTrue);
      expect(ok('https://8.8.8.8/img.png'), isTrue);
    });

    test('http, credentials, internal and junk hosts fail', () {
      for (final url in [
        'http://i.imgur.com/abc.png',
        'https://user:pass@i.imgur.com/abc.png',
        'https://localhost/img.png',
        'https://192.168.1.1/img.png',
        'https://10.0.0.5/img.png',
        'https://172.16.0.1/img.png',
        'https://127.0.0.1/img.png',
        'https://[::1]/img.png',
        'https://example/img.png',
        'https://exa mple.com/img.png',
        'https://i.imgur.com:8080/img.png',
        'javascript:alert(1)',
        'https://${'a' * 500}.com/img.png',
      ]) {
        expect(ok(url), isFalse, reason: url);
      }
    });

    test('account validation uses the same check', () {
      expect(
        FirestoreAccountListingsService.isValidListing(
          account(imageUrl: 'http://x.example.com/a.png'),
        ),
        isFalse,
      );
      expect(
        FirestoreAccountListingsService.isValidListing(
          account(imageUrl: 'https://i.imgur.com/a.png'),
        ),
        isTrue,
      );
    });
  });
}
