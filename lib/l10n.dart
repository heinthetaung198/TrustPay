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
  'advertiseHere': ('Advertise your business here',
      'သင့်လုပ်ငန်းကို ဒီမှာ ကြော်ငြာပါ'),
  'advertiseSub': ('Tap to learn more', 'အသေးစိတ် သိရန် နှိပ်ပါ'),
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
  // Post a listing
  'postListing': ('Post a listing', 'Listing တင်ရန်'),
  'merchantName': ('Merchant name', 'Merchant အမည်'),
  'currency': ('Currency', 'ငွေကြေး'),
  'direction': ('Direction', 'အရောင်းအဝယ်'),
  'sellForeign': ('I sell foreign currency', 'နိုင်ငံခြားငွေ ရောင်းမယ်'),
  'buyForeign': ('I buy foreign currency', 'နိုင်ငံခြားငွေ ဝယ်မယ်'),
  'margin': ('Margin (shave)', 'ခွာဈေး (Margin)'),
  'marginHint': ('Amount you shave off the reference rate',
      'Reference နှုန်းထဲက ခွာမယ့် ပမာဏ'),
  'minAmount': ('Min amount', 'အနည်းဆုံး ပမာဏ'),
  'maxAmount': ('Max amount', 'အများဆုံး ပမာဏ'),
  'referenceRate': ('Reference rate', 'Reference နှုန်း'),
  'yourMargin': ('Your margin', 'သင့်ခွာဈေး'),
  'yourRate': ('Your rate', 'သင့်နှုန်း'),
  'listingPosted': ('Listing posted!', 'Listing တင်ပြီးပြီ!'),
  'noListings': ('No listings yet', 'Listing မရှိသေးပါ'),
  'noListingsSub': ('Be the first merchant to post a listing',
      'ပထမဆုံး Merchant အဖြစ် Listing တင်ပါ'),
  'newBadge': ('New', 'အသစ်'),
  'merchantSells': ('Merchant sells', 'Merchant ရောင်းသည်'),
  'merchantBuys': ('Merchant buys', 'Merchant ဝယ်သည်'),
  'enterName': ('Enter your merchant name', 'Merchant အမည်ထည့်ပါ'),
  'enterNumber': ('Enter a valid number', 'မှန်ကန်တဲ့ ဂဏန်း ထည့်ပါ'),
  'marginNegative': ('Margin cannot be negative',
      'ခွာဈေး အနုတ်မဖြစ်ရပါ'),
  'marginTooHigh': ('Margin must be less than the reference rate',
      'ခွာဈေးက Reference နှုန်းထက် နည်းရမယ်'),
  'invalidAmounts': ('Max must be more than min, and both above 0',
      'Max က Min ထက် များပြီး နှစ်ခုလုံး 0 ထက် ကြီးရမယ်'),
  // Escrow / chat
  'chatEscrow': ('Chat & Escrow', 'ချက်နှင့် Escrow'),
  'escrowOrder': ('Escrow Order', 'Escrow အော်ဒါ'),
  'orderSummary': ('Order summary', 'အော်ဒါအကျဉ်းချုပ်'),
  'selectListing': ('No order selected', 'အော်ဒါ ရွေးမထားသေးပါ'),
  'selectListingSub': ('Pick a listing in the Marketplace to start',
      'စတင်ရန် Marketplace မှာ Listing ရွေးပါ'),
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
  'merchantSent': ('Merchant sent the funds', 'Merchant ငွေပို့ပြီး'),
  'done': ('Completed', 'ပြီးစီးပြီး'),
  'typeMessage': ('Type a message…', 'စာရိုက်ပါ…'),
  // Profile
  'myOrders': ('My Orders', 'ကျွန်ုပ်၏ အော်ဒါများ'),
  'boostListing': ('Boost My Listing', 'ကျွန်ုပ်၏ Listing ကို Boost လုပ်ရန်'),
  'wallet': ('Wallet', 'ပိုက်ဆံအိတ်'),
  'settings': ('Settings', 'ဆက်တင်များ'),
  'help': ('Help & Support', 'အကူအညီ'),
  'orderHistory': ('Order History', 'အော်ဒါမှတ်တမ်း'),
  'memberSince': ('Member since Dec 2026', 'Dec 2026 ကတည်းက အဖွဲ့ဝင်'),
  'noOrders': ('No orders yet', 'အော်ဒါ မရှိသေးပါ'),
  'noOrdersSub': ('Your orders will appear here',
      'သင့်အော်ဒါများ ဒီမှာ ပေါ်လာပါမယ်'),
};