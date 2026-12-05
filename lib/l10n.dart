/// Simple in-app localisation: English / Myanmar.
/// No third-party package — a plain map, so the toggle works offline.
class L10n {
  final bool my; // true = Myanmar, false = English
  const L10n(this.my);

  String get(String key) {
    final entry = _strings[key];
    if (entry == null) return key;
    return my ? entry.$2 : entry.$1;
  }

  String call(String key) => get(key);
}

const Map<String, (String, String)> _strings = {
  // Nav
  'home': ('Home', 'ပင်မ'),
  'marketplace': ('Marketplace', 'ဈေးကွက်'),
  'orders': ('Orders', 'အော်ဒါများ'),
  'profile': ('Profile', 'ပရိုဖိုင်'),
  // Home
  'tagline': ('Safe P2P trades, protected by escrow.',
      'Escrow နဲ့ ကာကွယ်ထားတဲ့ လုံခြုံတဲ့ P2P အရောင်းအဝယ်။'),
  'ads': ('ADS', 'ကြော်ငြာ'),
  'adTitle': ('Shwe Mandalay Mobile', 'ရွှေမန္တလေး မိုဘိုင်း'),
  'adBody': ('New phones on sale — 20% off', 'ဖုန်းအသစ်များ လျှော့ဈေး — 20% off'),
  'adCta': ('Shop now', 'ယခုဝယ်ယူရန်'),
  'rateTitle': ('Exchange Rate', 'ငွေလဲနှုန်း'),
  'rateUpdated': ('Updated just now', 'ခုလေးတင် အပ်ဒိတ်လုပ်ပြီး'),
  'rateUpdatedAt': ('Updated', 'အပ်ဒိတ်'),
  'rateLiveNote': ('Street rates (indicative) — updated hourly',
      'လမ်းပေါက်ဈေး (ခန့်မှန်း) — တစ်နာရီတစ်ခါ အပ်ဒိတ်'),
  'rateDemoNote': ('Demo rates — sample data', 'Demo နှုန်း — နမူနာဒေတာ'),
  'buy': ('Buy', 'ဝယ်'),
  'sell': ('Sell', 'ရောင်း'),
  'categories': ('Categories', 'အမျိုးအစားများ'),
  'moneyTransfer': ('Money Transfer', 'ငွေလွှဲ'),
  'gameAccounts': ('Game Accounts', 'ဂိမ်းအကောင့်များ'),
  'monetizedAccounts': ('Monetized Accounts', 'Monetized အကောင့်များ'),
  'boostedMerchants': ('Boosted Merchants', 'Boost လုပ်ထားသော Merchant များ'),
  'boost': ('BOOST', 'BOOST'),
  'online': ('Online', 'အွန်လိုင်း'),
  'offline': ('Offline', 'အော့ဖ်လိုင်း'),
  'trades': ('trades', 'အရောင်းအဝယ်'),
  'rate': ('Rate', 'နှုန်း'),
  'escrowProtected': ('Escrow Protected', 'Escrow ကာကွယ်မှု'),
  'escrowNote': ('Your money stays with TrustPay until both sides confirm.',
      'နှစ်ဖက်လုံး အတည်ပြုပြီးမှ ငွေကို လွှဲပေးပါတယ်။'),
  'order': ('Order', 'အော်ဒါ'),
  // Marketplace
  'all': ('All', 'အားလုံး'),
  'verifiedOnly': ('Verified', 'အတည်ပြုပြီး'),
  'onlineOnly': ('Online', 'အွန်လိုင်း'),
  'lowestRate': ('Lowest rate', 'နှုန်းအနိမ့်ဆုံး'),
  'trustVerified': ('Trust Verified', 'Trust အတည်ပြုပြီး'),
  'completed': ('completed', 'ပြီးစီးပြီး'),
  // Escrow / chat
  'chatEscrow': ('Chat & Escrow', 'ချက်နှင့် Escrow'),
  'escrowOrder': ('Escrow Order', 'Escrow အော်ဒါ'),
  'amount': ('Amount', 'ပမာဏ'),
  'fee': ('Fee (1%)', 'အခ (1%)'),
  'total': ('Total', 'စုစုပေါင်း'),
  'payToEscrow': ('Pay to Escrow', 'Escrow သို့ ပေးချေရန်'),
  'payTo': ('Pay to KPay (Escrow)', 'KPay (Escrow) သို့ ပေးချေရန်'),
  'demoPaid': ('Demo: payment simulated. Escrow confirmed.',
      'Demo: ပေးချေမှု အစမ်းလုပ်ပြီး။ Escrow အတည်ပြုပြီး။'),
  'orderCreated': ('Order created', 'အော်ဒါ ဖန်တီးပြီး'),
  'buyerPaid': ('Buyer paid to escrow', 'ဝယ်သူ Escrow သို့ ပေးချေပြီး'),
  'escrowConfirmed': ('Escrow confirmed', 'Escrow အတည်ပြုပြီး'),
  'merchantSent': ('Merchant sent USD', 'Merchant USD ပို့ပြီး'),
  'done': ('Completed', 'ပြီးစီးပြီး'),
  'typeMessage': ('Type a message…', 'စာရိုက်ပါ…'),
  // Profile
  'myOrders': ('My Orders', 'ကျွန်ုပ်၏ အော်ဒါများ'),
  'boostListing': ('Boost My Listing', 'ကျွန်ုပ်၏ Listing ကို Boost လုပ်ရန်'),
  'wallet': ('Wallet', 'ပိုက်ဆံအိတ်'),
  'settings': ('Settings', 'ဆက်တင်များ'),
  'help': ('Help & Support', 'အကူအညီ'),
  'orderHistory': ('Order History', 'အော်ဒါမှတ်တမ်း'),
  'active': ('Active', 'လက်ရှိ'),
  'rating': ('Rating', 'အဆင့်'),
  'logout': ('Log out', 'ထွက်ရန်'),
  'memberSince': ('Member since Dec 2026', 'Dec 2026 ကတည်းက အဖွဲ့ဝင်'),
  'statusActive': ('Active', 'လက်ရှိ'),
  'statusCompleted': ('Completed', 'ပြီးစီး'),
  'statusDisputed': ('Disputed', 'အငြင်းပွားနေ'),
};
