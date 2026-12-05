// TrustPay data models.
//
// No demo data: the app starts empty. Merchants post real listings
// (see [Listing]) and rates come from the live feed (rates.dart).
// Listings are priced by a *margin* ("shave") against TrustPay's
// reference rate — the effective rate is always computed at display
// time from the live rate, never stored, so a merchant's rate moves
// automatically when our rate moves.

enum Market { money, game, monetized }

/// A merchant's money-transfer listing.
///
/// [margin] is in the SAME unit as the number shown on the rate card
/// for that currency:
///   USD: MMK per $1        (e.g. ref 4,480, margin 10 -> rate 4,470)
///   THB: baht per 100,000 MMK (e.g. ref ฿759, margin 9 -> ฿750)
///   KRW/MYR/SGD: MMK per 1 unit
/// [side] 'sell' = merchant sells foreign currency to customers,
/// 'buy' = merchant buys foreign currency from customers.
/// Amounts are in the foreign currency.
class Listing {
  final String id;
  final String merchantName;
  final String currency; // USD, THB, KRW, MYR, SGD
  final String side; // 'sell' | 'buy'
  final double margin;
  final double minAmount;
  final double maxAmount;
  final DateTime createdAt;

  const Listing({
    required this.id,
    required this.merchantName,
    required this.currency,
    required this.side,
    required this.margin,
    required this.minAmount,
    required this.maxAmount,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'merchantName': merchantName,
        'currency': currency,
        'side': side,
        'margin': margin,
        'minAmount': minAmount,
        'maxAmount': maxAmount,
        'createdAt': createdAt.toIso8601String(),
      };

  factory Listing.fromJson(Map<String, dynamic> json) => Listing(
        id: json['id'] as String,
        merchantName: json['merchantName'] as String,
        currency: json['currency'] as String,
        side: json['side'] as String,
        margin: (json['margin'] as num).toDouble(),
        minAmount: (json['minAmount'] as num).toDouble(),
        maxAmount: (json['maxAmount'] as num).toDouble(),
        createdAt: DateTime.parse(json['createdAt'] as String),
      );
}

/// An order placed against a listing (kept for the Orders tab;
/// no orders exist until a real trade happens).
class OrderItem {
  final String id;
  final String title;
  final String amount;
  final String status; // active | completed | disputed
  final String date;

  const OrderItem({
    required this.id,
    required this.title,
    required this.amount,
    required this.status,
    required this.date,
  });
}

/// One escrow-chat message. Chats start empty — only an order-summary
/// system line is shown until either side writes something.
class ChatMessage {
  final String text;
  final bool fromMe;
  final String time;

  const ChatMessage(this.text, this.fromMe, this.time);
}
