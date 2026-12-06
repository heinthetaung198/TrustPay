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
//
// Backend models (Firestore — see backend-schema.md): [Listing]
// and [Order] carry the backend fields ([Listing.agentId]/[active],
// [Order.id]/[buyerId]/[agentId]/[status]) and [toMap]/[fromMap]
// round-trips. [ChatMessage] and [AgentApplication] are the escrow
// chat and agent-application models. Money math is UNCHANGED: fee
// is 1% of the exchange value.

import 'package:cloud_firestore/cloud_firestore.dart';

import 'rates.dart';

enum Market { money, game, monetized }

/// Parses a Firestore timestamp however it arrives: a [Timestamp],
/// an ISO-8601 string (old local JSON), a [DateTime], or epoch
/// millis. Returns null when the value is absent or unparseable.
DateTime? parseFirestoreDate(dynamic value) {
  if (value == null) return null;
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
  return null;
}

/// "14:05" style time for a chat message.
String formatChatTime(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:'
    '${time.minute.toString().padLeft(2, '0')}';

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
///
/// [agentId] is the agent's Firebase Auth uid ('' for listings
/// created before the backend, e.g. local test listings).
/// [active] is false when the agent paused the listing — paused
/// listings leave the public Marketplace but stay in the agent's
/// dashboard.
class Listing {
  final String id;
  final String agentId;
  final String agentName;
  final String currency; // USD, THB, KRW, MYR, SGD
  final double sellPrice;
  final double buyPrice;
  final double minAmount;
  final double maxAmount;
  final DateTime createdAt;
  final bool active;

  const Listing({
    required this.id,
    this.agentId = '',
    required this.agentName,
    required this.currency,
    required this.sellPrice,
    required this.buyPrice,
    required this.minAmount,
    required this.maxAmount,
    required this.createdAt,
    this.active = true,
  });

  Listing copyWith({
    String? id,
    String? agentId,
    String? agentName,
    String? currency,
    double? sellPrice,
    double? buyPrice,
    double? minAmount,
    double? maxAmount,
    DateTime? createdAt,
    bool? active,
  }) =>
      Listing(
        id: id ?? this.id,
        agentId: agentId ?? this.agentId,
        agentName: agentName ?? this.agentName,
        currency: currency ?? this.currency,
        sellPrice: sellPrice ?? this.sellPrice,
        buyPrice: buyPrice ?? this.buyPrice,
        minAmount: minAmount ?? this.minAmount,
        maxAmount: maxAmount ?? this.maxAmount,
        createdAt: createdAt ?? this.createdAt,
        active: active ?? this.active,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'agentId': agentId,
        'agentName': agentName,
        'currency': currency,
        'sellPrice': sellPrice,
        'buyPrice': buyPrice,
        'minAmount': minAmount,
        'maxAmount': maxAmount,
        'createdAt': createdAt.toIso8601String(),
        'active': active,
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
      agentId: json['agentId'] as String? ?? '',
      agentName: (json['agentName'] as String?) ??
          (json['merchantName'] as String?) ??
          'Agent',
      currency: json['currency'] as String,
      sellPrice: sell,
      buyPrice: buy,
      minAmount: (json['minAmount'] as num).toDouble(),
      maxAmount: (json['maxAmount'] as num).toDouble(),
      createdAt: DateTime.parse(json['createdAt'] as String),
      active: json['active'] as bool? ?? true,
    );
  }

  /// Firestore document map (see backend-schema.md §2.3).
  /// [createdAt] is written as a [Timestamp]; [updatedAt] is a
  /// server timestamp so edits are always stamped by the server.
  Map<String, dynamic> toMap() => {
        'id': id,
        'agentId': agentId,
        'agentName': agentName,
        'currency': currency,
        'sellPrice': sellPrice,
        'buyPrice': buyPrice,
        'minAmount': minAmount,
        'maxAmount': maxAmount,
        'active': active,
        'createdAt': Timestamp.fromDate(createdAt),
        'updatedAt': FieldValue.serverTimestamp(),
      };

  /// [docId] is the Firestore document id and wins over the 'id'
  /// field when both are present. A [Timestamp] or ISO-string
  /// [createdAt] both parse; missing [agentId]/[active] default
  /// to '' / true (pre-backend listings).
  factory Listing.fromMap(Map<String, dynamic> map, {String? docId}) {
    final sell = (map['sellPrice'] as num?)?.toDouble();
    final buy = (map['buyPrice'] as num?)?.toDouble();
    if (sell == null || buy == null) {
      throw const FormatException('listing has no buy/sell prices');
    }
    return Listing(
      id: docId ?? (map['id'] as String? ?? ''),
      agentId: map['agentId'] as String? ?? '',
      agentName: map['agentName'] as String? ?? 'Agent',
      currency: map['currency'] as String? ?? 'USD',
      sellPrice: sell,
      buyPrice: buy,
      minAmount: (map['minAmount'] as num?)?.toDouble() ?? 0,
      maxAmount: (map['maxAmount'] as num?)?.toDouble() ?? 0,
      createdAt: parseFirestoreDate(map['createdAt']) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      active: map['active'] as bool? ?? true,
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
///
/// Backend fields (see backend-schema.md §2.4): [id] is the
/// Firestore document id, [buyerId]/[agentId] are the trade's
/// participants, [status] is the order lifecycle state
/// ('pending_payment' first, then 'paid' -> 'confirmed' ->
/// 'agent_sent' -> 'completed', plus 'disputed' / 'cancelled' /
/// 'refunded'). When an order is read back from Firestore the
/// money snapshot stored at order time ([storedExchangeMmk] /
/// [storedFeeMmk] / [storedTotalMmk]) wins over recomputing, so
/// the totals can never drift from what was agreed.
class Order {
  final Listing listing;
  final String direction; // 'buy' | 'sell'
  final double amount; // foreign currency
  final int? payMmk; // Buy only: MMK the user pays
  final String id; // Firestore doc id ('' until created)
  final String buyerId; // '' until placed by a signed-in buyer
  final String agentId; // '' falls back to listing.agentId
  final String status; // see backend-schema.md §2.4 lifecycle
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final int? storedExchangeMmk; // money snapshot from Firestore
  final int? storedFeeMmk;
  final int? storedTotalMmk;

  const Order({
    required this.listing,
    required this.direction,
    required this.amount,
    this.payMmk,
    this.id = '',
    this.buyerId = '',
    this.agentId = '',
    this.status = 'pending_payment',
    this.createdAt,
    this.updatedAt,
    this.storedExchangeMmk,
    this.storedFeeMmk,
    this.storedTotalMmk,
  });

  /// The agent on this trade — the order's own [agentId], or the
  /// listing owner's id when the order was built locally.
  String get resolvedAgentId => agentId.isNotEmpty ? agentId : listing.agentId;

  String get listingId => listing.id;
  String get agentName => listing.agentName;
  String get currency => listing.currency;

  Order copyWith({
    String? id,
    String? buyerId,
    String? agentId,
    String? status,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) =>
      Order(
        listing: listing,
        direction: direction,
        amount: amount,
        payMmk: payMmk,
        id: id ?? this.id,
        buyerId: buyerId ?? this.buyerId,
        agentId: agentId ?? this.agentId,
        status: status ?? this.status,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        storedExchangeMmk: storedExchangeMmk,
        storedFeeMmk: storedFeeMmk,
        storedTotalMmk: storedTotalMmk,
      );

  /// The agent's stored price for this direction: buyers pay the
  /// agent's sell price; sellers get the agent's buy price.
  double get effectiveDisplay =>
      direction == 'buy' ? listing.sellPrice : listing.buyPrice;

  /// The price snapshotted into the order at order time.
  double get price => effectiveDisplay;

  /// MMK per 1 unit of foreign currency at the agent's SELL price
  /// (what a buyer pays per unit).
  double get unitMmk => mmkPerUnit(listing.currency, effectiveDisplay);

  /// MMK actually exchanged: Buy = pay / 1.01 (fee stripped out);
  /// Sell = amount x rate. The stored snapshot wins when present.
  int get exchangeMmk =>
      storedExchangeMmk ??
      ((direction == 'buy' && payMmk != null)
          ? (payMmk! / 1.01).round()
          : (amount * unitMmk).round());

  /// TrustPay's 1% escrow fee on the exchange value. Buy: whatever
  /// of the pay is left after the exchange (pay - exchange), so
  /// pay = exchange + fee exactly. Sell: 1% of the base value.
  /// The stored snapshot wins when present.
  int get feeMmkValue =>
      storedFeeMmk ??
      ((direction == 'buy' && payMmk != null)
          ? payMmk! - exchangeMmk
          : (exchangeMmk * 0.01).round());

  /// Total MMK the user pays (Buy = the pay itself) or receives
  /// (Sell = base - fee). The stored snapshot wins when present.
  int get totalMmkValue =>
      storedTotalMmk ??
      (direction == 'buy'
          ? (payMmk ?? exchangeMmk + feeMmkValue)
          : exchangeMmk - feeMmkValue);

  /// Aliases matching the Firestore field names — the dashboard
  /// and order lists use these.
  int get feeMmk => feeMmkValue;
  int get totalMmk => totalMmkValue;

  /// Foreign the user receives (Buy) — the exchanged MMK at the
  /// agent's sell price; the amount sold (Sell).
  double get receiveForeign =>
      direction == 'buy' ? exchangeMmk / unitMmk : amount;

  /// "1 USD = 5,359 MMK" style text for the stored price.
  /// [rate] is only used for formatting (base label, decimals).
  String rateText(CurrencyRate rate) => priceRateText(rate, effectiveDisplay);

  /// Firestore document map (see backend-schema.md §2.4). Money
  /// fields are the snapshot computed from the agent's stored
  /// prices at order time. [createdAt] is a server timestamp
  /// unless this order already carries one.
  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'listingId': listing.id,
      'agentId': resolvedAgentId,
      'agentName': listing.agentName,
      'currency': listing.currency,
      'direction': direction,
      'price': effectiveDisplay,
      'amount': amount,
      'exchangeMmk': exchangeMmk,
      'feeMmk': feeMmkValue,
      'totalMmk': totalMmkValue,
      'status': status,
      'createdAt': createdAt != null
          ? Timestamp.fromDate(createdAt!)
          : FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (id.isNotEmpty) map['id'] = id;
    if (buyerId.isNotEmpty) map['buyerId'] = buyerId;
    if (payMmk != null) map['payMmk'] = payMmk;
    return map;
  }

  /// [listing] is the full listing when the caller has it (the
  /// escrow screen passes the listing the order was placed
  /// against). Without it, a minimal listing is rebuilt from the
  /// stored fields (both prices = the snapshotted [price], so the
  /// money getters still agree with the snapshot).
  factory Order.fromMap(Map<String, dynamic> map,
      {Listing? listing, String? docId}) {
    final createdAt = parseFirestoreDate(map['createdAt']);
    final price = (map['price'] as num?)?.toDouble();
    final currency = map['currency'] as String? ?? 'USD';
    final amount = (map['amount'] as num?)?.toDouble() ?? 0;
    listing ??= Listing(
      id: map['listingId'] as String? ?? '',
      agentId: map['agentId'] as String? ?? '',
      agentName: map['agentName'] as String? ?? 'Agent',
      currency: currency,
      sellPrice: price ?? 0,
      buyPrice: price ?? 0,
      minAmount: 0,
      maxAmount: amount,
      createdAt: createdAt ?? DateTime.fromMillisecondsSinceEpoch(0),
    );
    return Order(
      listing: listing,
      direction: map['direction'] as String? ?? 'buy',
      amount: amount,
      payMmk: (map['payMmk'] as num?)?.toInt(),
      id: docId ?? (map['id'] as String? ?? ''),
      buyerId: map['buyerId'] as String? ?? '',
      agentId: map['agentId'] as String? ?? '',
      status: map['status'] as String? ?? 'pending_payment',
      createdAt: createdAt,
      updatedAt: parseFirestoreDate(map['updatedAt']),
      storedExchangeMmk: (map['exchangeMmk'] as num?)?.toInt(),
      storedFeeMmk: (map['feeMmk'] as num?)?.toInt(),
      storedTotalMmk: (map['totalMmk'] as num?)?.toInt(),
    );
  }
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

/// One escrow-chat message.
///
/// The old positional constructor is the LOCAL message used by the
/// escrow screen for system lines and for messages typed while
/// offline / before an order exists in Firestore: [text], whether
/// it is [fromMe], the "HH:mm" [time], [isAdmin] for the admin
/// system line. The Firestore fields ([id], [senderId],
/// [senderRole], [senderName], [createdAt], [isSystem]) ride along
/// for messages read back from chats/{orderId}/messages (see
/// backend-schema.md §2.5); [senderRole] is 'buyer' | 'agent' |
/// 'admin' — the sender's role in THIS trade.
class ChatMessage {
  final String text;
  final bool fromMe;
  final String time;
  final bool isAdmin;
  final String? id;
  final String? senderId;
  final String senderRole;
  final String? senderName;
  final DateTime? createdAt;
  final bool isSystem;

  const ChatMessage(this.text, this.fromMe, this.time,
      {this.isAdmin = false,
      this.id,
      this.senderId,
      this.senderRole = '',
      this.senderName,
      this.createdAt,
      this.isSystem = false});

  /// Firestore document map (see backend-schema.md §2.5).
  /// [createdAt] is a server timestamp unless already set.
  Map<String, dynamic> toMap() => {
        'senderId': senderId,
        'senderRole': senderRole,
        'senderName': senderName,
        'text': text,
        'isSystem': isSystem,
        'createdAt': createdAt != null
            ? Timestamp.fromDate(createdAt!)
            : FieldValue.serverTimestamp(),
      };

  /// [docId] is the Firestore message id. [fromMe] is always
  /// false here — the caller knows the current uid and decides
  /// who "me" is. [time] is derived from [createdAt].
  factory ChatMessage.fromMap(Map<String, dynamic> map, {String? docId}) {
    final createdAt = parseFirestoreDate(map['createdAt']);
    final senderRole = map['senderRole'] as String? ?? '';
    return ChatMessage(
      map['text'] as String? ?? '',
      false,
      createdAt == null ? '' : formatChatTime(createdAt),
      isAdmin: senderRole == 'admin',
      id: docId ?? (map['id'] as String?),
      senderId: map['senderId'] as String?,
      senderRole: senderRole,
      senderName: map['senderName'] as String?,
      createdAt: createdAt,
      isSystem: map['isSystem'] as bool? ?? false,
    );
  }
}

/// An application to become a TrustPay agent (see
/// backend-schema.md §2.2). One document per applicant, id ==
/// applicant's Auth uid. [applicantId] is that uid; [uid] is an
/// alias for it. [status] is 'pending' | 'approved' | 'rejected'.
class AgentApplication {
  final String applicantId;
  final String name;
  final String contact;
  final List<String> currencies;
  final String status;
  final DateTime createdAt;
  final DateTime? decidedAt;
  final String? decidedBy;
  final String? note;

  const AgentApplication({
    required this.applicantId,
    required this.name,
    required this.contact,
    required this.currencies,
    this.status = 'pending',
    required this.createdAt,
    this.decidedAt,
    this.decidedBy,
    this.note,
  });

  /// Alias — the doc id is the applicant's uid.
  String get uid => applicantId;

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'applicantId': applicantId,
      'name': name,
      'contact': contact,
      'currencies': currencies,
      'status': status,
      'createdAt': Timestamp.fromDate(createdAt),
    };
    if (decidedAt != null) {
      map['decidedAt'] = Timestamp.fromDate(decidedAt!);
    }
    if (decidedBy != null) map['decidedBy'] = decidedBy;
    if (note != null) map['note'] = note;
    return map;
  }

  factory AgentApplication.fromMap(Map<String, dynamic> map,
      {String? docId}) {
    final currencies = map['currencies'];
    return AgentApplication(
      applicantId: docId ?? (map['applicantId'] as String? ?? ''),
      name: map['name'] as String? ?? '',
      contact: map['contact'] as String? ?? '',
      currencies: currencies is List
          ? currencies.map((e) => e.toString()).toList()
          : const <String>[],
      status: map['status'] as String? ?? 'pending',
      createdAt: parseFirestoreDate(map['createdAt']) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      decidedAt: parseFirestoreDate(map['decidedAt']),
      decidedBy: map['decidedBy'] as String?,
      note: map['note'] as String?,
    );
  }
}
