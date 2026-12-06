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

  /// Direction-neutral trade count for listing cards — the same on
  /// the Buy and Sell tabs: EN "0 trades", Myanmar "အော်ဒါ 0".
  String tradesCount(int n) => my ? 'အော်ဒါ $n' : '$n trades';

  /// "≈ 99,010 MMK worth" — the MMK value of foreign received.
  String worthMmk(String mmk) => my ? '≈ $mmk MMK ဖိုး' : '≈ $mmk MMK worth';

  /// Gross-up hint under the Buy breakdown: paying [exact] MMK
  /// exchanges exactly that much, so the user must transfer
  /// [transfer] (= exact x 1.01) to get it in full.
  String grossUpHint(String exact, String transfer) => my
      ? '$exact MMK ဖိုး အတိအကျလိုချင်ရင် $transfer MMK လွှဲပေးပါ (1% အခ အပါအဝင်)'
      : 'Want exactly $exact MMK worth? Transfer $transfer MMK (includes 1% fee)';

  /// Buy pay-amount range error (MMK).
  String payRangeError(String min, String max) => my
      ? 'ပမာဏက $min မှ $max MMK အတွင်း ဖြစ်ရမယ်'
      : 'Amount must be between $min and $max MMK';

  /// Sell amount range error (foreign currency) — mirrors
  /// [payRangeError] for the Sell side of the order card.
  String amountRangeError(String min, String max, String currency) => my
      ? 'ပမာဏက $min မှ $max $currency အတွင်း ဖြစ်ရမယ်'
      : 'Amount must be between $min and $max $currency';

  /// Buy pay-amount range line under the input (MMK).
  String mmkRange(String min, String max) => my
      ? 'အနည်းဆုံး $min MMK – အများဆုံး $max MMK'
      : 'Min $min MMK – Max $max MMK';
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
  'monetizedAccounts': ('Monetized Accounts', 'Monetized အကောင့်'),
  'boost': ('BOOST', 'BOOST'),
  'online': ('Online', 'အွန်လိုင်း'),
  'offline': ('Offline', 'အော့ဖ်လိုင်း'),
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
  'agentName': ('Agent name', 'Agent အမည်'),
  'agent': ('Agent', 'Agent'),
  'currency': ('Currency', 'ငွေကြေး'),
  'sellPrice': ('Your sell price', 'သင့်ရောင်းဈေး'),
  'buyPrice': ('Your buy price', 'သင့်ဝယ်ဈေး'),
  'priceMustBePositive': ('Price must be above 0', 'ဈေးက 0 ထက် ကြီးရမယ်'),
  'minAmount': ('Min amount', 'အနည်းဆုံး ပမာဏ'),
  'maxAmount': ('Max amount', 'အများဆုံး ပမာဏ'),
  'referenceRate': ('Reference rate', 'Reference နှုန်း'),
  'referenceGuide': ('Guide only — your prices are yours to set',
      'လမ်းညွှန်သာ — သင့်ဈေးက သင့်သဘောပါ'),
  'buyersPayYou': ('Buyers pay you', 'ဝယ်သူ သင့်ထံ ပေးရမည့် နှုန်း'),
  'sellersGetFromYou': (
      'Sellers get from you', 'ရောင်းသူ သင့်ထံမှ ရမည့် နှုန်း'),
  'listingPosted': ('Listing posted!', 'Listing တင်ပြီးပြီ!'),
  'noListings': ('No listings yet', 'Listing မရှိသေးပါ'),
  'noListingsSub': ('Only approved agents post listings',
      'အတည်ပြုထားတဲ့ Agent တွေပဲ Listing တင်နိုင်ပါတယ်'),
  'newBadge': ('New', 'အသစ်'),
  'enterName': ('Enter your agent name', 'Agent အမည်ထည့်ပါ'),
  'enterNumber': ('Enter a valid number', 'မှန်ကန်တဲ့ ဂဏန်း ထည့်ပါ'),
  'invalidAmounts': ('Max must be more than min, and both above 0',
      'Max က Min ထက် များပြီး နှစ်ခုလုံး 0 ထက် ကြီးရမယ်'),
  // Order card
  'youPay': ('You pay', 'သင် ပေးရမည်'),
  'youReceive': ('You receive', 'သင် ရရှိမည်'),
  'payAmountMmk': ('Pay amount (MMK)', 'ပေးရမည့် ပမာဏ (MMK)'),
  'exchangeValue': ('Exchange value', 'လဲလှယ်မည့် တန်ဖိုး'),
  'cancel': ('Cancel', 'Cancel'),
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
  // Net total the user RECEIVES (Sell): the gross "သင် ရရှိမည်"
  // label was misleading — it showed the amount BEFORE the fee.
  'totalYouWillReceive': (
      'Total you will receive', 'သင် ရရှိမည့် စုစုပေါင်း'),
  'payToEscrow': ('Pay to Escrow', 'Escrow သို့ ပေးချေရန်'),
  'sendToEscrow': ('Send to Escrow', 'Escrow သို့ ပို့ရန်'),
  'payTo': ('Pay to KPay (Escrow)', 'KPay (Escrow) သို့ ပေးချေရန်'),
  'receiveViaKpay': ('Receive via KPay', 'KPay ဖြင့် လက်ခံရရှိမည်'),
  'demoPaid': ('Demo: payment simulated. Escrow confirmed.',
      'Demo: ပေးချေမှု အစမ်းလုပ်ပြီး။ Escrow အတည်ပြုပြီး။'),
  'orderCreated': ('Order created', 'အော်ဒါ ဖန်တီးပြီး'),
  'buyerPaid': ('Buyer paid to escrow', 'ဝယ်သူ Escrow သို့ ပေးချေပြီး'),
  'youSentToEscrow': ('You sent to escrow', 'သင် Escrow သို့ ပို့ပြီး'),
  'escrowConfirmed': ('Escrow confirmed', 'Escrow အတည်ပြုပြီး'),
  'agentSent': ('Agent sent the funds', 'Agent ငွေပို့ပြီး'),
  'agentSentMmk': ('Agent sent MMK', 'Agent MMK ပို့ပြီး'),
  'done': ('Completed', 'ပြီးစီးပြီး'),
  'typeMessage': ('Type a message…', 'စာရိုက်ပါ…'),
  // Chat participants & notification
  'you': ('You', 'သင်'),
  'adminGary': ('Admin Gary', 'Admin Gary'),
  'adminWillSendKpay': (
      'Admin Gary will send the KPay number in this chat',
      'Admin Gary က ဒီ chat ထဲမှာ KPay နံပါတ် ပို့ပေးပါမယ်'),
  'notifyAdminAgent': ('Notify Admin & Agent',
      'Admin နှင့် Agent ကို အကြောင်းကြားရန်'),
  'notiSent': ('Notification sent to Admin & Agent',
      'Admin နှင့် Agent ထံ အကြောင်းကြားချက် ပို့ပြီးပြီ'),
  'youNotified': ('You notified Admin & Agent',
      'သင် Admin နှင့် Agent ကို အကြောင်းကြားလိုက်ပြီ'),
  // Dashboard / agent application / admin panel / agent dashboard
  'dashboard': ('Dashboard', 'ဒက်ရှ်ဘုတ်'),
  'agentDashboard': ('Agent Dashboard', 'Agent ဒက်ရှ်ဘုတ်'),
  'adminPanel': ('Admin Panel', 'Admin Panel'),
  'applyToBeAgent': ('Apply to be an agent', 'Agent အဖြစ် လျှောက်ထားရန်'),
  'becomeAgent': ('Become an agent', 'Agent ဖြစ်ရန်'),
  'agentIntroBody': (
      'Agents post their own listings and trade as merchants on TrustPay.',
      'Agent တွေက TrustPay မှာ ကိုယ့် Listing ကိုယ်တင်ပြီး merchant အနေနဲ့ ရောင်းဝယ်ကြပါတယ်။'),
  'agentIntroNoNeed': (
      'You don\'t need to apply to buy or sell — apply only if you want to trade as a merchant.',
      'ဝယ်ရောင်းလုပ်ဖို့ လျှောက်စရာ မလိုပါဘူး — merchant အနေနဲ့ ရောင်းဝယ်ချင်မှသာ လျှောက်ပါ။'),
  'agentApplication': ('Agent application', 'Agent လျှောက်လွှာ'),
  'yourName': ('Your name', 'သင့်အမည်'),
  'contactPhoneTelegram': ('Contact (phone / Telegram)',
      'ဆက်သွယ်ရန် (ဖုန်း / Telegram)'),
  'currenciesYouTrade': ('Currencies you trade',
      'သင် ရောင်းဝယ်မည့် ငွေကြေးများ'),
  'selectAtLeastOneCurrency': ('Pick at least one currency',
      'ငွေကြေးအနည်းဆုံး တစ်မျိုး ရွေးပါ'),
  'enterYourName': ('Enter your name', 'သင့်အမည် ထည့်ပါ'),
  'enterContact': ('Enter a phone number or Telegram',
      'ဖုန်း (သို့) Telegram ထည့်ပါ'),
  'submitApplication': ('Submit application', 'လျှောက်လွှာ တင်ရန်'),
  'applicationSubmitted': ('Application submitted!',
      'လျှောက်လွှာ တင်ပြီးပြီ!'),
  'applicationPending': ('Application pending',
      'လျှောက်လွှာ စောင့်ဆိုင်းနေသည်'),
  'applicationUnderReview': (
      'Your application is under review. Admin Gary will approve it soon.',
      'သင့်လျှောက်လွှာကို စစ်ဆေးနေပါတယ်။ Admin Gary က မကြာခင် အတည်ပြုပေးပါမယ်။'),
  'applicationApproved': ('Application approved',
      'လျှောက်လွှာ အတည်ပြုပြီး'),
  'applicationRejected': ('Application rejected',
      'လျှောက်လွှာ ပယ်ချခံရသည်'),
  'applicationStatus': ('Application status', 'လျှောက်လွှာ အခြေအနေ'),
  'pendingApplications': ('Pending applications',
      'စောင့်ဆိုင်းနေသော လျှောက်လွှာများ'),
  'approvedAgents': ('Approved agents', 'အတည်ပြုပြီး Agent များ'),
  'noPendingApplications': ('No pending applications',
      'စောင့်ဆိုင်းနေသော လျှောက်လွှာ မရှိပါ'),
  'noApprovedAgents': ('No approved agents yet',
      'အတည်ပြုပြီး Agent မရှိသေးပါ'),
  'approve': ('Approve', 'အတည်ပြုရန်'),
  'reject': ('Reject', 'ပယ်ချရန်'),
  'decisionRecorded': ('Decision recorded', 'ဆုံးဖြတ်ချက် မှတ်တမ်းတင်ပြီး'),
  'submitted': ('Submitted', 'တင်ပြီး'),
  'contact': ('Contact', 'ဆက်သွယ်ရန်'),
  'currencies': ('Currencies', 'ငွေကြေးများ'),
  'myListings': ('My Listings', 'ကျွန်ုပ်၏ Listing များ'),
  'incomingOrders': ('Incoming Orders', 'ဝင်လာသော အော်ဒါများ'),
  'earnings': ('Earnings', 'ဝင်ငွေ'),
  'totalFeesEarned': ('Total fees earned (1%)',
      'ရရှိသော စုစုပေါင်း အခ (1%)'),
  'completedOrdersCount': ('Completed orders', 'ပြီးစီးသော အော်ဒါများ'),
  'noMyListings': ('No listings yet', 'Listing မရှိသေးပါ'),
  'noMyListingsSub': ('Create your first listing below',
      'အောက်မှာ ပထမဆုံး Listing ဖန်တီးပါ'),
  'noIncomingOrders': ('No incoming orders yet',
      'ဝင်လာသော အော်ဒါ မရှိသေးပါ'),
  'newListing': ('New listing', 'Listing အသစ်'),
  'editListing': ('Edit listing', 'Listing ပြင်ရန်'),
  'saveListing': ('Save listing', 'Listing သိမ်းရန်'),
  'pauseListing': ('Pause', 'ခေတ္တရပ်ရန်'),
  'resumeListing': ('Resume', 'ပြန်စရန်'),
  'active': ('Active', 'Active'),
  'paused': ('Paused', 'ခေတ္တရပ်ထားသည်'),
  'boostStatus': ('Boost status', 'Boost အခြေအနေ'),
  'boostNotBoosted': ('Not boosted', 'Boost မလုပ်ထားပါ'),
  'boostRequested': ('Boost requested', 'Boost တောင်းထားသည်'),
  'boostActive': ('Boost active', 'Boost active ဖြစ်နေသည်'),
  'requestBoost': ('Request Boost', 'Boost တောင်းရန်'),
  'boostComingSoon': (
      'Boost requests are coming soon — please contact Admin Gary for now.',
      'Boost တောင်းခြင်းက မကြာခင် ရပါမယ် — အခု Admin Gary ကို ဆက်သွယ်ပေးပါ။'),
  'boostRequestedNote': (
      'Boost requested. Admin Gary will contact you.',
      'Boost တောင်းပြီးပြီ။ Admin Gary က ဆက်သွယ်ပါမယ်။'),
  'signInWithGoogle': ('Sign in with Google', 'Google ဖြင့် ဝင်ရောက်ရန်'),
  'signInToContinue': ('Sign in to continue',
      'ဆက်လုပ်ရန် ဝင်ရောက်ပေးပါ'),
  'signOut': ('Sign out', 'ထွက်ရန်'),
  'signedInAs': ('Signed in as', 'ဝင်ရောက်ထားသည်'),
  'accessDenied': ('Access denied', 'ဝင်ခွင့် မရှိပါ'),
  'accessDeniedSub': ('This page is not available for your account.',
      'ဒီစာမျက်နှာက သင့်အကောင့်အတွက် မရပါ။'),
  'role': ('Role', 'အခန်းကဏ္ဍ'),
  'roleUser': ('User', 'အသုံးပြုသူ'),
  'roleAgentPending': ('Agent application pending',
      'Agent လျှောက်လွှာ စောင့်ဆိုင်းနေသည်'),
  'roleAgent': ('Agent', 'Agent'),
  'roleAdmin': ('Admin', 'Admin'),
  'somethingWentWrong': ('Something went wrong. Please try again.',
      'တစ်ခုခု မှားသွားပါတယ်။ ထပ်ကြိုးစားပေးပါ။'),
  'servicesUnavailable': (
      'Services are not available right now. Please try again later.',
      'ဝန်ဆောင်မှု အခု မရသေးပါ။ နောက်မှ ထပ်ကြိုးစားပေးပါ။'),
  'buyer': ('Buyer', 'ဝယ်သူ'),
  'status': ('Status', 'အခြေအနေ'),
  'viewAgentDashboard': ('View Agent Dashboard',
      'Agent ဒက်ရှ်ဘုတ် ကြည့်ရန်'),
  'goToDashboard': ('Go to Dashboard', 'ဒက်ရှ်ဘုတ်သို့ သွားရန်'),
  'openDashboard': ('Open Dashboard', 'ဒက်ရှ်ဘုတ် ဖွင့်ရန်'),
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