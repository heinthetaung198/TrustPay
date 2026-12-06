// TrustPay data models.
//
// No demo data: the app starts empty. Agents post real listings
// (see [Listing]) and rates come from the live feed (rates.dart).
// An agent sets their OWN buy and sell prices (see [Listing]) —
// TrustPay's reference rate is only a guide, never a constraint,
// so an agent may price above it if they want. Prices are stored
// as-is and used directly; nothing is computed from the reference.
//
// One listing covers BOTH directions (unlike a one-way merchant
// listing): an agent both buys and sells the currency. The user
// picks Buy (user buys foreign currency from the agent) or Sell
// (user sells foreign currency to the agent) on the Marketplace.

import 'rates.dart';

enum Market { money, game, monetized }

/// An agent's money-transfer listing.
///
/// [sellPrice] is the price at which the agent SELLS foreign
/// currency — what a user BUYING from the agent pays per unit.
/// [buyPrice] is the price at which the agent BUYS foreign
/// currency — what a user SELLING to the agent gets per unit.
/// Both are in the SAME unit as the number shown on the rate card
/// for that currency:
///   USD: MMK per $1        (e.g. sell 5,359, buy 5,253)
///   THB: baht per 100,000 MMK (e.g. sell ฿646, buy ฿633)
///   KRW/MYR/SGD: MMK per 1 unit
/// The agent types both prices directly; either may be above
/// TrustPay's reference rate. Amounts are in the foreign currency.
class Listing {
  final String id;
  final String agentName;
  final String currency; // USD, THB, KRW, MYR, SGD
  final double sellPrice;
  final double buyPrice;
  final double minAmount;
  final double maxAmount;
  final DateTime createdAt;

  const Listing({
    required this.id,
    required this.agentName,
    required this.currency,
    required this.sellPrice,
    required this.buyPrice,
    required this.minAmount,
    required this.maxAmount,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'agentName': agentName,
        'currency': currency,
        'sellPrice': sellPrice,
        'buyPrice': buyPrice,
        'minAmount': minAmount,
        'maxAmount': maxAmount,
        'createdAt': createdAt.toIso8601String(),
      };

  factory Listing.fromJson(Map<String, dynamic> json) {
    // Old listings stored 'merchantName' and a one-way 'side' —
    // the name migrates, the side is ignored (listings are
    // two-way now). Old margin-only listings have no prices and
    // are dropped by the caller (see ListingsStore._load).
    final sell = (json['sellPrice'] as num?)?.toDouble();
    final buy = (json['buyPrice'] as num?)?.toDouble();
    if (sell == null || buy == null) {
      throw const FormatException('listing has no buy/sell prices');
    }
    return Listing(
      id: json['id'] as String,
      agentName: (json['agentName'] as String?) ??
          (json['merchantName'] as String?) ??
          'Agent',
      currency: json['currency'] as String,
      sellPrice: sell,
      buyPrice: buy,
      minAmount: (json['minAmount'] as num).toDouble(),
      maxAmount: (json['maxAmount'] as num).toDouble(),
      createdAt: DateTime.parse(json['createdAt'] as String),
    );
  }
}

/// A confirmed order: a user buying from / selling to an agent.
///
/// [direction] is from the USER's perspective:
/// 'buy' = user buys foreign currency from the agent,
/// 'sell' = user sells foreign currency to the agent.
/// Money is computed from the agent's STORED prices, so totals are
/// fixed when the order is placed — the reference rate never moves
/// them.
///
/// For BUY the user types the MMK they want to PAY ([payMmk]):
/// the fee is 1% of the pay, so the MMK actually exchanged is
/// pay / 1.01 and the user receives that worth of foreign
/// currency. [amount] is the foreign amount derived from the pay
/// (exchange / rate) — it is what the escrow summary shows.
/// For SELL the user types the foreign [amount] and the MMK
/// figures are computed from it as before (base - 1% fee).
class Order {
  final Listing listing;
  final String direction; // 'buy' | 'sell'
  final double amount; // foreign currency
  final int? payMmk; // Buy only: MMK the user pays

  const Order({
    required this.listing,
    required this.direction,
    required this.amount,
    this.payMmk,
  });

  /// The agent's stored price for this direction: buyers pay the
  /// agent's sell price; sellers get the agent's buy price.
  double get effectiveDisplay =>
      direction == 'buy' ? listing.sellPrice : listing.buyPrice;

  /// MMK per 1 unit of foreign currency at the stored price.
  double get unitMmk => mmkPerUnit(listing.currency, effectiveDisplay);

  /// MMK actually exchanged: Buy = pay / 1.01 (fee stripped out);
  /// Sell = amount x rate.
  int get exchangeMmk => (direction == 'buy' && payMmk != null)
      ? (payMmk! / 1.01).round()
      : (amount * unitMmk).round();

  /// TrustPay's 1% escrow fee on the exchange value. Buy: whatever
  /// of the pay is left after the exchange (pay - exchange), so
  /// pay = exchange + fee exactly. Sell: 1% of the base value.
  int get feeMmkValue => (direction == 'buy' && payMmk != null)
      ? payMmk! - exchangeMmk
      : (exchangeMmk * 0.01).round();

  /// Total MMK the user pays (Buy = the pay itself) or receives
  /// (Sell = base - fee).
  int get totalMmkValue => direction == 'buy'
      ? (payMmk ?? exchangeMmk + feeMmkValue)
      : exchangeMmk - feeMmkValue;

  /// Foreign the user receives (Buy) — the exchanged MMK at the
  /// agent's sell price; the amount sold (Sell).
  double get receiveForeign =>
      direction == 'buy' ? exchangeMmk / unitMmk : amount;

  /// "1 USD = 5,359 MMK" style text for the stored price.
  /// [rate] is only used for formatting (base label, decimals).
  String rateText(CurrencyRate rate) => priceRateText(rate, effectiveDisplay);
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
