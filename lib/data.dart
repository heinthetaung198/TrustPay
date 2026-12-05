// Mock / demo data only. No real backend, no real payments,
// no real KPay numbers. Everything here is local sample data
// so the UI can be tested end to end.

enum Market { money, game, monetized }

class Merchant {
  final String name;
  final double rating;
  final int trades;
  final int rate; // MMK per USD
  final bool online;
  final bool boosted;
  final bool verified;
  final int completion; // %

  const Merchant({
    required this.name,
    required this.rating,
    required this.trades,
    required this.rate,
    required this.online,
    required this.boosted,
    required this.verified,
    required this.completion,
  });
}

class Listing {
  final String title;
  final Market market;
  final String price;
  final Merchant merchant;
  final bool boosted;

  const Listing({
    required this.title,
    required this.market,
    required this.price,
    required this.merchant,
    this.boosted = false,
  });
}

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

class ChatMessage {
  final String text;
  final bool fromMe;
  final String time;

  const ChatMessage(this.text, this.fromMe, this.time);
}

// --- Merchants (demo names from the approved mockups) ---
const Merchant koAung = Merchant(
  name: 'Ko Aung',
  rating: 4.9,
  trades: 1240,
  rate: 4500,
  online: true,
  boosted: true,
  verified: true,
  completion: 99,
);

const Merchant aungTradeHub = Merchant(
  name: 'Aung Trade Hub',
  rating: 4.9,
  trades: 1240,
  rate: 4500,
  online: true,
  boosted: true,
  verified: true,
  completion: 99,
);

const Merchant moeCrypto = Merchant(
  name: 'Moe Crypto',
  rating: 4.8,
  trades: 860,
  rate: 4500,
  online: true,
  boosted: true,
  verified: true,
  completion: 98,
);

const Merchant yangonFx = Merchant(
  name: 'Yangon FX',
  rating: 4.7,
  trades: 640,
  rate: 4495,
  online: true,
  boosted: true,
  verified: true,
  completion: 97,
);

const Merchant shweYadanar = Merchant(
  name: 'Shwe Yadanar',
  rating: 4.8,
  trades: 512,
  rate: 4490,
  online: false,
  boosted: false,
  verified: true,
  completion: 98,
);

const List<Merchant> boostedMerchants = [
  aungTradeHub,
  moeCrypto,
  yangonFx,
];

const List<Listing> demoListings = [
  Listing(
    title: 'USD 100 — fast transfer',
    market: Market.money,
    price: '450,000 MMK',
    merchant: aungTradeHub,
    boosted: true,
  ),
  Listing(
    title: 'USD 500 — best rate',
    market: Market.money,
    price: '2,247,500 MMK',
    merchant: yangonFx,
  ),
  Listing(
    title: 'USD 50 — instant',
    market: Market.money,
    price: '225,000 MMK',
    merchant: moeCrypto,
  ),
  Listing(
    title: 'PUBG Mobile — Mythic account, Lv 72',
    market: Market.game,
    price: '380,000 MMK',
    merchant: moeCrypto,
  ),
  Listing(
    title: 'Mobile Legends — Mythical Glory, 120 skins',
    market: Market.game,
    price: '520,000 MMK',
    merchant: aungTradeHub,
    boosted: true,
  ),
  Listing(
    title: 'Genshin Impact — AR 58, 5★ x8',
    market: Market.game,
    price: '650,000 MMK',
    merchant: shweYadanar,
  ),
  Listing(
    title: 'YouTube channel — 52K subs, monetized',
    market: Market.monetized,
    price: '1,850,000 MMK',
    merchant: aungTradeHub,
  ),
  Listing(
    title: 'TikTok account — 120K followers, monetized',
    market: Market.monetized,
    price: '2,400,000 MMK',
    merchant: moeCrypto,
    boosted: true,
  ),
  Listing(
    title: 'Facebook page — 88K followers, monetized',
    market: Market.monetized,
    price: '1,200,000 MMK',
    merchant: shweYadanar,
  ),
];

const List<OrderItem> demoOrders = [
  OrderItem(
    id: '#TP-1042',
    title: 'USD 100 from Ko Aung',
    amount: '454,500 MMK',
    status: 'active',
    date: 'Today, 10:24 AM',
  ),
  OrderItem(
    id: '#TP-1038',
    title: 'PUBG Mobile account',
    amount: '380,000 MMK',
    status: 'completed',
    date: 'Dec 1, 2026',
  ),
  OrderItem(
    id: '#TP-1031',
    title: 'USD 250 from Yangon FX',
    amount: '1,123,750 MMK',
    status: 'completed',
    date: 'Nov 28, 2026',
  ),
  OrderItem(
    id: '#TP-1027',
    title: 'TikTok account — 120K followers',
    amount: '2,400,000 MMK',
    status: 'disputed',
    date: 'Nov 25, 2026',
  ),
];

const List<ChatMessage> demoChat = [
  ChatMessage('Hello! I want to buy USD 100.', true, '10:21 AM'),
  ChatMessage('Hello, sure. Rate is 4500 MMK per USD.',
      false, '10:22 AM'),
  ChatMessage('Total is 454,500 MMK with the 1% fee. Please pay to escrow.',
      false, '10:22 AM'),
  ChatMessage('Okay, I will pay now.', true, '10:23 AM'),
  ChatMessage('Please confirm once you receive it.', true, '10:24 AM'),
];

/// Escrow math for the demo order: USD 100.
/// 100 x 4500 = 450,000 MMK + 1% fee (4,500) = 454,500 MMK total.
const int escrowUsd = 100;
const int escrowRate = 4500;
const int escrowBase = 450000;
const int escrowFee = 4500;
const int escrowTotal = 454500;
