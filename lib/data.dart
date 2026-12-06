// TrustPay data models.
//
// No demo data: the app starts empty. Agents post real listings
// (see [Listing]) and rates come from the live feed (rates.dart).
// Listings are priced by a *margin* ("shave") against TrustPay's
// reference rate — the effective rate is always computed at display
// time from the live rate, never stored, so an agent's rate moves
// automatically when our rate moves.
//
// One listing covers BOTH directions (unlike a one-way merchant
// listing): an agent both buys and sells the currency. The user
// picks Buy (user buys foreign currency from the agent) or Sell
// (user sells foreign currency to the agent) on the Marketplace.

import 'rates.dart';

enum Market { money, game, monetized }

/// An agent's money-transfer listing.
///
/// [margin] is in the SAME unit as the number shown on the rate card
/// for that currency:
///   USD: MMK per $1        (e.g. ref 4,480, margin 10 -> rate 4,470)
///   THB: baht per 100,000 MMK (e.g. ref ฿759, margin 9 -> ฿750)
///   KRW/MYR/SGD: MMK per 1 unit
/// Amounts are in the foreign currency.
class Listing {
  final String id;
  final String agentName;
  final String currency; // USD, THB, KRW, MYR, SGD
  final double margin;
  final double minAmount;
  final double maxAmount;
  final DateTime createdAt;

  const Listing({
    required this.id,
    required this.agentName,
    required this.currency,
    required this.margin,
    required this.minAmount,
    required this.maxAmount,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'agentName': agentName,
        'currency': currency,
        'margin': margin,
        'minAmount': minAmount,
        'maxAmount': maxAmount,
        'createdAt': createdAt.toIso8601String(),
      };

  factory Listing.fromJson(Map<String, dynamic> json) => Listing(
        id: json['id'] as String,
        // Old listings stored 'merchantName' and a one-way 'side' —
        // the name migrates, the side is ignored (listings are
        // two-way now).
        agentName: (json['agentName'] as String?) ??
            (json['merchantName'] as String?) ??
            'Agent',
        currency: json['currency'] as String,
        margin: (json['margin'] as num).toDouble(),
        minAmount: (json['minAmount'] as num).toDouble(),
        maxAmount: (json['maxAmount'] as num).toDouble(),
        createdAt: DateTime.parse(json['createdAt'] as String),
      );
}

/// A confirmed order: a user buying from / selling to an agent.
///
/// [direction] is from the USER's perspective:
/// 'buy' = user buys foreign currency from the agent,
/// 'sell' = user sells foreign currency to the agent.
/// Money is computed live from the reference rate (see the helpers
/// below), so totals move when the rate moves — nothing is stored.
class Order {
  final Listing listing;
  final String direction; // 'buy' | 'sell'
  final double amount; // foreign currency

  const Order({
    required this.listing,
    required this.direction,
    required this.amount,
  });

  /// Effective display rate for this direction: reference minus margin.
  /// Buyers pay the agent's sell rate; sellers get the agent's buy rate.
  double effectiveDisplay(CurrencyRate rate) => effectiveDisplayValue(
      rate, direction == 'buy' ? 'sell' : 'buy', listing.margin);

  /// MMK per 1 unit of foreign currency at the live effective rate.
  double unitMmk(CurrencyRate rate) =>
      mmkPerUnit(listing.currency, effectiveDisplay(rate));

  /// MMK value of [amount] before the fee.
  int baseMmk(CurrencyRate rate, double amount) =>
      (amount * unitMmk(rate)).round();

  /// TrustPay's 1% escrow fee on the base value.
  int feeMmk(CurrencyRate rate, double amount) =>
      (baseMmk(rate, amount) * 0.01).round();

  /// Buy: user pays base + fee. Sell: user receives base - fee.
  int totalMmk(CurrencyRate rate, double amount) => direction == 'buy'
      ? baseMmk(rate, amount) + feeMmk(rate, amount)
      : baseMmk(rate, amount) - feeMmk(rate, amount);

  /// "1 USD = 4,470 MMK" style text for the live effective rate.
  String rateText(CurrencyRate rate) => effectiveRateText(
      rate, direction == 'buy' ? 'sell' : 'buy', listing.margin);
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
/// system line and an admin line are shown until either side writes
/// something. [isAdmin] marks a system line that comes from Admin.
class ChatMessage {
  final String text;
  final bool fromMe;
  final String time;
  final bool isAdmin;

  const ChatMessage(this.text, this.fromMe, this.time,
      {this.isAdmin = false});
}
