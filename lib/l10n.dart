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

  /// Localized order-status label for the escrow card and the
  /// Orders list (raw Firestore status strings must never show).
  String orderStatus(String status) => switch (status) {
        'pending_agent' => get('statusPendingAgent'),
        'pending_payment' => get('statusPendingPayment'),
        'paid' => get('statusPaid'),
        'confirmed' => get('statusConfirmed'),
        'agent_sent' => get('statusAgentSent'),
        'completed' => get('statusCompleted'),
        'disputed' => get('statusDisputed'),
        'cancelled' => get('statusCancelled'),
        'refunded' => get('statusRefunded'),
        _ => status,
      };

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
  'pricingMode': ('Pricing', 'ဈေးသတ်မှတ်ပုံ'),
  'fixedPrice': ('Fixed', 'ဈေးအသေ'),
  'floatingPrice': ('Floating', 'ဈေးလိုက်ပြောင်း'),
  'floatingNote': (
      'Prices follow the reference rate automatically — no need to keep editing.',
      'ဈေးက reference နှုန်းအတိုင်း အလိုအလျောက် လိုက်ပြောင်းမယ် — ခဏခဏ ပြင်စရာ မလိုဘူး။'),
  'sellMargin': ('Sell margin %', 'ရောင်းဈေး margin %'),
  'buyMargin': ('Buy margin %', 'ဝယ်ဈေး margin %'),
  'marginRangeError': ('Margin must be -10% to +10%',
      'Margin က -10% မှ +10% အတွင်း ဖြစ်ရမယ်'),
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
  'closeOrder': ('Close order', 'အော်ဒါ ပိတ်ရန်'),
  'closeOrderConfirmTitle': ('Close this order?', 'ဒီအော်ဒါကို ပိတ်မလား?'),
  'closeOrderConfirmBody': (
    'Only close after the buy/sell is finished. Chat will be locked.',
    'အရောင်းအဝယ် ပြီးမှသာ ပိတ်ပါ။ Chat ကို ပိတ်ထားပါမယ်။'
  ),
  'orderClosed': ('Order closed', 'အော်ဒါ ပိတ်ပြီးပါပြီ'),
  'chatClosed': (
    'This order is closed. Chat is locked.',
    'ဒီအော်ဒါ ပိတ်ပြီးပါပြီ။ Chat ပိတ်ထားပါတယ်။'
  ),
  'statusPendingAgent': ('Waiting for agent', 'Agent အတည်ပြုရန် စောင့်နေ'),
  'statusPendingPayment': ('Pending payment', 'ငွေပေးချေရန် စောင့်နေ'),
  'confirmPrice': ('Confirm price', 'ဈေး အတည်ပြုရန်'),
  'rejectOrder': ('Reject', 'ပယ်ချရန်'),
  'waitingAgentConfirm': (
      'Waiting for the agent/seller to confirm the price. Do NOT pay yet — pay only after confirmation. The agent should confirm quickly.',
      'Agent/ရောင်းသူက ဈေး အတည်ပြုရန် စောင့်နေပါသည်။ ငွေ မပေးချေပါနှင့် — အတည်ပြုပြီးမှသာ ပေးချေပါ။ Agent က မြန်မြန် အတည်ပြုပေးပါ။'),
  'agentConfirmedPayNow': (
      'Price confirmed. Buyer may now pay Admin Gary — Admin Gary will send the KPay number in this chat.',
      'ဈေး အတည်ပြုပြီးပါပြီ။ ဝယ်သူက Admin Gary ထံ ငွေ ပေးချေနိုင်ပါပြီ — KPay နံပါတ်ကို Admin Gary က ဒီ chat မှာ ပို့ပေးပါမယ်။'),
  'orderRejected': ('Order rejected', 'အော်ဒါ ပယ်ချလိုက်ပါပြီ'),
  // Order window (Gary 2026-12-19: money 30 min, account
  // 2 hours; paid/disputed never auto-cancel).
  'orderExpiresIn': (
      'Order expires in', 'အော်ဒါ ပယ်ဖျက်ရန် ကျန်ချိန်'),
  'orderExpired': (
      'Order cancelled — not completed within 30 minutes.',
      'အော်ဒါ ပယ်ဖျက်လိုက်ပါပြီ — မိနစ် ၃၀ အတွင်း မပြီးဆုံးခဲ့ပါ။'),
  'orderExpiredAccount': (
      'Order cancelled — not completed within 2 hours.',
      'အော်ဒါ ပယ်ဖျက်လိုက်ပါပြီ — ၂ နာရီအတွင်း မပြီးဆုံးခဲ့ပါ။'),
  'orderNoAutoCancel': (
      'No auto-cancel — Admin will close this order.',
      'အလိုအလျောက် ပယ်ဖျက်မည် မဟုတ်ပါ — Admin က ပိတ်ပေးပါမည်။'),
  // Step buttons (Gary 2026-12-19): each party marks their
  // step; from 'paid' on there is no auto-cancel.
  'stepPaid': ('I have paid', 'ငွေလွှဲပြီးပြီ'),
  'stepPaidBody': (
    'Only tap after you have sent the money to Admin Gary. After this, the order will not auto-cancel.',
    'Admin Gary ထံ ငွေ လွှဲပြီးမှသာ နှိပ်ပါ။ ဒီနောက်ပိုင်း အော်ဒါ အလိုအလျောက် ပယ်ဖျက်မည် မဟုတ်ပါ။'),
  'stepPaidDone': (
    'Buyer has paid. Admin Gary will confirm receipt.',
    'ဝယ်သူ ငွေလွှဲပြီးပါပြီ။ Admin Gary က ငွေရကြောင်း အတည်ပြုပေးပါမည်။'),
  'stepPaymentReceived': ('Payment received', 'ငွေရပြီ'),
  'stepPaymentReceivedBody': (
    'Only tap after the money has arrived. The agent/seller will then send.',
    'ငွေ ရောက်ပြီးမှသာ နှိပ်ပါ။ ပြီးရင် Agent/ရောင်းသူက ပို့ပေးပါမည်။'),
  'stepPaymentReceivedDone': (
    'Admin Gary received the payment. Agent/seller, please send now.',
    'Admin Gary ငွေ ရပြီးပါပြီ။ Agent/ရောင်းသူ အခု ပို့ပေးပါ။'),
  'stepSent': ('Sent', 'ပို့ပြီးပြီ'),
  'stepSentBody': (
    'Only tap after you have sent the money to the buyer.',
    'ဝယ်သူထံ ငွေ ပို့ပြီးမှသာ နှိပ်ပါ။'),
  'stepSentDone': (
    'Agent has sent. Buyer, please check and confirm receipt.',
    'Agent ပို့ပြီးပါပြီ။ ဝယ်သူ စစ်ပြီး ရကြောင်း အတည်ပြုပေးပါ။'),
  'stepAccountHandedOver': (
    'Account handed over', 'အကောင့် လွှဲပြီးပြီ'),
  'stepAccountHandedOverBody': (
    'Only tap after you have handed over the account details in this chat.',
    'ဒီ chat မှာ အကောင့် အချက်အလက်တွေ လွှဲပြီးမှသာ နှိပ်ပါ။'),
  'stepAccountHandedOverDone': (
    'Seller has handed over the account. Buyer, secure it with the checklist, then confirm receipt.',
    'ရောင်းသူ အကောင့် လွှဲပြီးပါပြီ။ ဝယ်သူ checklist အတိုင်း လုံခြုံအောင်လုပ်ပြီး ရကြောင်း အတည်ပြုပေးပါ။'),
  'stepReceived': ('Received', 'ရပြီ'),
  'stepReceivedBody': (
    'Only tap after you have received and checked everything. This completes the order and releases the escrow.',
    'အားလုံး ရပြီး စစ်ပြီးမှသာ နှိပ်ပါ။ အော်ဒါ ပြီးဆုံးပြီး escrow ငွေ ထုတ်ပေးပါမည်။'),
  'stepReceivedDone': (
    'Buyer confirmed receipt. Order completed.',
    'ဝယ်သူ ရကြောင်း အတည်ပြုပြီးပါပြီ။ အော်ဒါ ပြီးဆုံးပါပြီ။'),
  'pingCooldown': (
      'Already notified — please wait 5 minutes before pinging again.',
      'အကြောင်းကြားပြီးပါပြီ — ထပ်ပို့ရန် ၅ မိနစ် စောင့်ပါ။'),
  'pingFailed': (
      'Notification could not be sent. Try again.',
      'အကြောင်းကြားချက် ပို့မရပါ။ ထပ်စမ်းကြည့်ပါ။'),
  'priceConfirmed': ('Price confirmed', 'ဈေး အတည်ပြုပြီးပါပြီ'),
  'priceFloor': ('Min price (optional)', 'အနိမ့်ဆုံး ဈေး (မထည့်လည်း ရ)'),
  'priceCeiling': ('Max price (optional)', 'အမြင့်ဆုံး ဈေး (မထည့်လည်း ရ)'),
  'boundsNote': (
      'If the floating price moves outside this range, the listing pauses until it comes back.',
      'Floating ဈေးက ဒီအပိုင်းအခြားပြင် ရောက်သွားရင် Listing ခေတ္တရပ်ထားပြီး ပြန်ဝင်မှ ပြန်ဖွင့်ပါမယ်။'),
  'boundsError': ('Min price must be below max price, both above 0',
      'အနိမ့်ဆုံး ဈေးက အမြင့်ဆုံးထက် နည်းပြီး နှစ်ခုလုံး 0 ထက် ကြီးရမယ်'),
  'listingPausedBounds': ('Paused — price out of range',
      'ခေတ္တရပ်ထား — ဈေး အပိုင်းအခြားပြင် ရောက်နေ'),
  'listingPausedStale': ('Paused — rate updating',
      'ခေတ္တရပ်ထား — နှုန်း အပ်ဒိတ် လုပ်နေ'),
  'listingPausedJump': ('Paused — rate moved sharply',
      'ခေတ္တရပ်ထား — နှုန်း ရုတ်တရက် ပြောင်းနေ'),
  'statusPaid': ('Paid', 'ပေးချေပြီး'),
  'statusConfirmed': ('Confirmed', 'အတည်ပြုပြီး'),
  'statusAgentSent': ('Agent sent', 'Agent ပို့ပြီး'),
  'statusCompleted': ('Completed', 'ပြီးစီးပြီး'),
  'statusDisputed': ('Disputed', 'အငြင်းပွားနေ'),
  // Dispute path (audit M9): any participant can raise it from
  // an open order; Admin Gary then resolves it.
  'raiseDispute': ('Raise dispute', 'အငြင်းပွားမှု တင်ရန်'),
  'disputeConfirmTitle': ('Raise a dispute?', 'အငြင်းပွားမှု တင်မလား?'),
  'disputeConfirmBody': (
    'Admin Gary will review this order and decide. The order will not auto-cancel while disputed. Explain the problem in the chat.',
    'Admin Gary က ဒီအော်ဒါကို စစ်ပြီး ဆုံးဖြတ်ပေးပါမယ်။ အငြင်းပွားနေချိန် အော်ဒါ အလိုအလျောက် ပယ်ဖျက်မည် မဟုတ်ပါ။ ပြဿနာကို chat မှာ ရှင်းပြပေးပါ။'),
  'disputeRaised': (
    'Dispute raised. Admin Gary will review this order.',
    'အငြင်းပွားမှု တင်ပြီးပါပြီ။ Admin Gary က ဒီအော်ဒါကို စစ်ပေးပါမယ်။'),
  'statusCancelled': ('Cancelled', 'ပယ်ဖျက်ပြီး'),
  'statusRefunded': ('Refunded', 'ငွေပြန်အမ်းပြီး'),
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
  'agentDashboard': ('Agent Dashboard', 'Agent ဒက်ရှ်ဘုတ်'),
  'back': ('Back', 'နောက်သို့'),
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
  'allOrders': ('All Orders', 'အော်ဒါအားလုံး'),
  'signInToOrder': ('Sign in to place an order',
      'အော်ဒါတင်ရန် ဝင်ရောက်ပေးပါ'),
  'cannotOrderOwnListing': ('You cannot order your own listing',
      'ကိုယ့် Listing ကို ကိုယ်တိုင် အော်ဒါ တင်လို့ မရပါ'),
  'signInToSeeOrders': ('Sign in to see your orders',
      'သင့်အော်ဒါများ ကြည့်ရန် ဝင်ရောက်ပေးပါ'),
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
  'tradingStats': ('Trading summary', 'ရောင်းဝယ် စာရင်းချုပ်'),
  'totalBought': ('Total bought', 'ဝယ်ယူမှု စုစုပေါင်း'),
  'totalSold': ('Total sold', 'ရောင်းချမှု စုစုပေါင်း'),
  'totalTraded': ('Total traded', 'ရောင်းဝယ်မှု စုစုပေါင်း'),
  'platformVolume': ('Platform volume', 'Platform စုစုပေါင်း'),
  'feesCollected': ('Fees collected (1%)', 'ရရှိသော အခ (1%)'),
  'openOrdersCount': ('Open orders', 'ဖွင့်ထားသော အော်ဒါ'),
  'asBuyer': ('As buyer', 'ဝယ်သူအဖြစ်'),
  'seeAll': ('See all', 'အားလုံးကြည့်ရန်'),
  'history': ('History', 'မှတ်တမ်း'),
  'openOrders': ('Open Orders', 'ဖွင့်ထားသော အော်ဒါများ'),
  'noOpenOrders': ('No open orders', 'ဖွင့်ထားသော အော်ဒါ မရှိပါ'),
  'noOpenOrdersSub': (
    'Closed orders are in History, top right',
    'ပိတ်ထားသော အော်ဒါများကို အပေါ်ညာဘက် မှတ်တမ်းမှာ ကြည့်ပါ'
  ),
  'noHistoryOrders': ('No closed orders yet', 'ပိတ်ထားသော အော်ဒါ မရှိသေးပါ'),
  'noHistoryOrdersSub': (
    'Completed, cancelled and refunded orders will appear here',
    'ပြီးစီး၊ ပယ်ဖျက်၊ ပြန်အမ်းသော အော်ဒါများ ဒီမှာ ပေါ်လာပါမယ်'
  ),
  'memberSince': ('Member since Dec 2026', 'Dec 2026 ကတည်းက အဖွဲ့ဝင်'),
  // Telegram notifications (Profile connect card)
  'telegramTitle': ('Telegram notifications', 'Telegram အကြောင်းကြားချက်'),
  'telegramSub': (
    'Get order alerts in Telegram — sound works even with the screen off.',
    'အော်ဒါ အကြောင်းကြားချက်ကို Telegram မှာ ရယူပါ — screen ပိတ်ထားလည်း အသံထွက်ပါတယ်။'
  ),
  'telegramConnect': ('Connect Telegram', 'Telegram ချိတ်ရန်'),
  'telegramConnected': ('Telegram connected', 'Telegram ချိတ်ပြီးပါပြီ'),
  'telegramDisconnect': ('Disconnect', 'ဖြုတ်ရန်'),
  'telegramOpenHint': (
    'Telegram opened — tap Start there to finish connecting.',
    'Telegram ပွင့်လာပါပြီ — ချိတ်ဆက်မှု ပြီးအောင် Start ကို နှိပ်ပါ။'
  ),
  'noOrders': ('No orders yet', 'အော်ဒါ မရှိသေးပါ'),
  'noOrdersSub': ('Your orders will appear here',
      'သင့်အော်ဒါများ ဒီမှာ ပေါ်လာပါမယ်'),
  // Settings
  'language': ('Language', 'ဘာသာစကား'),
  'languageEnglish': ('English', 'English'),
  'languageMyanmar': ('Myanmar', 'မြန်မာ'),
  'notifications': ('Notifications', 'အကြောင်းကြားချက်များ'),
  'notificationsOn': ('On', 'ဖွင့်ထားသည်'),
  'notificationsOff': ('Off', 'ပိတ်ထားသည်'),
  'notificationsNote': (
      'Allow notifications in your browser to get order updates. While the app is open they appear as a banner at the top; otherwise they arrive as a phone notification.',
      'အော်ဒါ အပ်ဒိတ်များ ရရန် browser မှာ notification ခွင့်ပြုထားပါ။ App ဖွင့်ထားချိန် အပေါ်မှာ banner အနေနဲ့ ပေါ်ပြီး၊ မဟုတ်ရင် ဖုန်း notification အနေနဲ့ ရောက်လာပါမယ်။'),
  // Notifications screen (bell button)
  'noNotifications': ('No notifications yet', 'အကြောင်းကြားချက် မရှိသေးပါ'),
  'noNotificationsSub': ('Notifications you receive will appear here',
      'လက်ခံရရှိတဲ့ အကြောင်းကြားချက်တွေ ဒီမှာ ပေါ်လာမယ်'),
  'about': ('About', 'အကြောင်း'),
  'aboutBody': (
      'TrustPay is a P2P escrow platform. Your money stays with Admin Gary, the escrow holder, until the trade is confirmed — so you cannot be scammed.',
      'TrustPay က P2P escrow platform ဖြစ်ပါတယ်။ အရောင်းအဝယ် အတည်ပြုပြီးမှသာ ငွေကို လွှဲပေးတာမို့ လိမ်မခံရပါဘူး — အဲဒီအချိန်အထိ ငွေက escrow ကိုင်သူ Admin Gary ထံမှာ ရှိနေပါတယ်။'),
  'appVersion': ('Version 0.1.0', 'ဗားရှင်း 0.1.0'),
  // Help
  'howEscrowWorks': ('How escrow works', 'Escrow က ဘယ်လို အလုပ်လုပ်လဲ'),
  'howEscrowWorksBody': (
      '1. Pick a listing and place an order.\n2. Send the payment to Admin Gary with KPay — Admin Gary will send the KPay number in the chat.\n3. Admin Gary confirms the payment and tells the agent to send the money.\n4. You receive the money. If anything goes wrong, Admin Gary holds the money until it is sorted out.',
      '၁။ Listing ရွေးပြီး အော်ဒါ တင်ပါ။\n၂။ Admin Gary ထံ KPay နဲ့ ပေးချေပါ — KPay နံပါတ်ကို Admin Gary က chat ထဲမှာ ပို့ပေးပါမယ်။\n၃။ Admin Gary က ငွေရတာ အတည်ပြုပြီး agent ကို ငွေပို့ခိုင်းပါမယ်။\n၄။ သင် ငွေ လက်ခံရရှိပါမယ်။ တစ်ခုခု မှားယွင်းရင် Admin Gary က ငွေ ကိုင်ထားပြီး ဖြေရှင်းပေးပါမယ်။'),
  'howToBuy': ('How to buy', 'ဘယ်လို ဝယ်မလဲ'),
  'howToBuyBody': (
      'Go to Marketplace, pick a currency and a listing, enter the amount and confirm. The order opens a chat with the agent and Admin Gary.',
      'Marketplace မှာ ငွေကြေးနဲ့ Listing ရွေးပြီး ပမာဏ ထည့်ကာ အတည်ပြုပါ။ အော်ဒါက agent နဲ့ Admin Gary ပါတဲ့ chat ကို ဖွင့်ပေးပါမယ်။'),
  'howToSell': ('How to sell', 'ဘယ်လို ရောင်းမလဲ'),
  'howToSellBody': (
      'Go to Marketplace, switch to Sell, pick a listing, enter the amount and confirm. The agent sends you the money after Admin Gary confirms the trade.',
      'Marketplace မှာ Sell ကို ပြောင်းပြီး Listing ရွေးကာ ပမာဏ ထည့်ပြီး အတည်ပြုပါ။ Admin Gary က အရောင်းအဝယ် အတည်ပြုပြီးမှ agent က သင့်ကို ငွေပို့ပါမယ်။'),
  'escrowFeeTitle': ('The 1% fee', '1% အခ'),
  'escrowFeeBody': (
      'Every trade costs a 1% escrow fee on the exchange value. You always see the fee and the total before you confirm.',
      'အရောင်းအဝယ်တိုင်းမှာ လဲလှယ်တန်ဖိုးရဲ့ 1% အခ ကောက်ပါတယ်။ အတည်ပြုခင် အခနဲ့ စုစုပေါင်းကို အမြဲ မြင်ရပါမယ်။'),
  'paymentsManualTitle': ('Payments are manual', 'ပေးချေမှုက လူကိုယ်တိုင် လုပ်ရပါတယ်'),
  'paymentsManualBody': (
      'There is no automatic payment inside the app. You pay Admin Gary with KPay, and the agent sends the money the same way. Admin Gary will send the KPay number in the chat — never send money to a KPay number from anyone else.',
      'App ထဲမှာ အလိုအလျောက် ပေးချေမှု မရှိပါ။ Admin Gary ကို KPay နဲ့ ပေးချေပြီး agent ကလည်း အဲဒီလိုပဲ ငွေပို့ပါတယ်။ KPay နံပါတ်ကို Admin Gary က chat ထဲမှာ ပို့ပေးပါမယ် — တခြားသူ့ရဲ့ KPay နံပါတ်ကို ငွေ လုံးဝ မပို့ပါနဲ့။'),
  'needMoreHelp': ('Still need help?', 'နောက်ထပ် အကူအညီ လိုသေးလား'),
  'needMoreHelpBody': (
      'Message Admin Gary in any order chat.',
      'အော်ဒါ chat တစ်ခုခုမှာ Admin Gary ကို စာပို့ပါ။'),
  // Boost
  'whatIsBoost': ('What is Boost?', 'Boost ဆိုတာ ဘာလဲ'),
  'whatIsBoostBody': (
      'Boost is paid promotion for merchants. A boosted merchant\'s listings appear at the top of the homepage, so buyers see them first and the merchant sells more easily.',
      'Boost ဆိုတာ merchant တွေအတွက် ငွေပေးကြော်ငြာခြင်း ဖြစ်ပါတယ်။ Boost လုပ်ထားတဲ့ merchant ရဲ့ Listing တွေက ပင်မစာမျက်နှာရဲ့ အပေါ်ဆုံးမှာ ပေါ်ပြီး ဝယ်သူတွေ အရင်ဆုံး မြင်ရတာမို့ merchant က ပိုလွယ်လွယ်ရောင်းရပါတယ်။'),
  'boostPriceTitle': ('How much does Boost cost?', 'Boost က ဘယ်လောက် ကျလဲ'),
  'boostPriceBody': (
      'Boost pricing is set by Admin Gary. There is no fixed price in the app — message Admin Gary to ask about the current Boost price.',
      'Boost ဈေးကို Admin Gary က သတ်မှတ်ပါတယ်။ App ထဲမှာ သတ်မှတ်ဈေး မရှိပါ — လက်ရှိ Boost ဈေးကို Admin Gary ကို မေးပေးပါ။'),
  'boostNextStep': ('How to get Boost', 'Boost ဘယ်လို ရမလဲ'),
  'boostNextStepBody': (
      'Message Admin Gary in any order chat and ask about Boost. He will tell you the current price and turn it on for your listings.',
      'အော်ဒါ chat တစ်ခုခုမှာ Admin Gary ကို စာပို့ပြီး Boost အကြောင်း မေးပါ။ လက်ရှိဈေးကို ပြောပြပြီး သင့် Listing တွေအတွက် ဖွင့်ပေးပါမယ်။'),
  // Wallet
  'walletNoBalance': ('No in-app balance', 'App ထဲမှာ လက်ကျန်ငွေ မရှိပါ'),
  'walletNoBalanceBody': (
      'TrustPay does not hold a balance for you in the app. Every payment is made manually with KPay to Admin Gary, who holds the money in escrow until the trade is confirmed.',
      'TrustPay က App ထဲမှာ သင့်အတွက် လက်ကျန်ငွေ မကိုင်ထားပါ။ ပေးချေမှုတိုင်းကို Admin Gary ထံ KPay နဲ့ လူကိုယ်တိုင် ပေးချေရပြီး၊ အရောင်းအဝယ် အတည်ပြုပြီးမှ ငွေ လွှဲပေးပါတယ်။'),
  'walletFeeTitle': ('Escrow fee: 1%', 'Escrow အခ: 1%'),
  'walletFeeBody': (
      'Every trade costs a 1% fee on the exchange value. The fee and the total are shown before you confirm any order.',
      'အရောင်းအဝယ်တိုင်းမှာ လဲလှယ်တန်ဖိုးရဲ့ 1% အခ ကောက်ပါတယ်။ အော်ဒါ အတည်ပြုခင် အခနဲ့ စုစုပေါင်းကို ပြပေးပါတယ်။'),
  'walletHowToPay': ('How to pay', 'ဘယ်လို ပေးချေမလဲ'),
  'walletHowToPayBody': (
      'Place an order in the Marketplace. Admin Gary will send the KPay number in the order chat — send the exact total shown on the order, then confirm in the chat.',
      'Marketplace မှာ အော်ဒါ တင်ပါ။ Admin Gary က KPay နံပါတ်ကို အော်ဒါ chat ထဲမှာ ပို့ပေးပါမယ် — အော်ဒါမှာ ပြထားတဲ့ စုစုပေါင်း အတိအကျကို ပို့ပြီး chat မှာ အတည်ပြုပေးပါ။'),

  // Account marketplace (game / monetized accounts)
  'accountMarket': ('Account Market', 'အကောင့်ဈေးကွက်'),
  'sellAccount': ('Sell account', 'အကောင့် ရောင်းရန်'),
  'myAccountListings': ('My listings', 'ကျွန်ုပ်၏ Listing'),
  'allAccounts': ('All', 'အားလုံး'),
  'noAccountListings': ('No accounts for sale yet', 'ရောင်းမည့် အကောင့် မရှိသေးပါ'),
  'noAccountListingsSub': ('Be the first — tap Sell account to list yours.',
      'ပထမဆုံး ဖြစ်ပါစေ — အကောင့် ရောင်းရန် ကို နှိပ်ပြီး တင်ပါ။'),
  'seller': ('Seller', 'ရောင်းသူ'),
  'verifiedSeller': ('Verified seller', 'အတည်ပြုပြီး ရောင်းသူ'),
  'price': ('Price', 'ဈေးနှုန်း'),
  'buyNow': ('Buy now', 'အခု ဝယ်ရန်'),
  'accountCategory': ('Category', 'အမျိုးအစား'),
  'platformName': ('Game / platform name', 'ဂိမ်း / platform အမည်'),
  'platformHint': ('e.g. Mobile Legends, YouTube, TikTok',
      'ဥပမာ Mobile Legends, YouTube, TikTok'),
  'accountTitle': ('Title', 'ခေါင်းစဉ်'),
  'accountTitleHint': ('e.g. Mythic account, 120 skins',
      'ဥပမာ Mythic အကောင့်၊ skin 120 ခု'),
  'accountDescription': ('Description', 'အသေးစိတ်'),
  'accountDescriptionHint': (
      'Level / rank, followers, monetization status, what is included…',
      'Level / rank၊ followers၊ monetization အခြေအနေ၊ ပါဝင်သည့်အရာများ…'),
  'priceMmk': ('Price (MMK)', 'ဈေးနှုန်း (MMK)'),
  'imageUrlOptional': ('Image URL (optional)', 'ပုံ URL (မထည့်လည်း ရသည်)'),
  'imageUrlHint': ('https://… screenshot link', 'https://… screenshot လင့်ခ်'),
  'preview': ('Preview', 'အစမ်းကြည့်ရန်'),
  'publishListing': ('Publish listing', 'Listing တင်ရန်'),
  'listingPublished': ('Listing published!', 'Listing တင်ပြီးပြီ!'),
  'enterPlatform': ('Enter the game / platform name',
      'ဂိမ်း / platform အမည် ထည့်ပါ'),
  'enterTitle': ('Enter a title', 'ခေါင်းစဉ် ထည့်ပါ'),
  'enterDescription': ('Enter a description', 'အသေးစိတ် ထည့်ပါ'),
  'enterValidPrice': ('Enter a price above 0', '0 ထက် ကြီးသော ဈေး ထည့်ပါ'),
  'invalidImageUrl': ('Image URL must be a valid https:// link',
      'ပုံ URL က မှန်ကန်တဲ့ https:// လင့်ခ် ဖြစ်ရမယ်'),
  // Report listing (audit M3)
  'reportListing': ('Report listing', 'Listing ကို တိုင်ကြားရန်'),
  'reportReasonHint': ('Why are you reporting this? (optional)',
      'ဘာကြောင့် တိုင်ကြားတာလဲ? (မထည့်လည်း ရသည်)'),
  'reportSent': ('Report sent. Admin Gary will review it.',
      'တိုင်ကြားချက် ပို့ပြီးပါပြီ။ Admin Gary က စစ်ပေးပါမယ်။'),
  'signInToReport': ('Sign in to report a listing',
      'Listing တိုင်ကြားရန် ဝင်ရောက်ပေးပါ'),
  // Reserved display names (audit H4)
  'nameNotAllowed': (
    'This name is not allowed — do not use Admin/TrustPay/Official names.',
    'ဒီအမည် သုံးလို့ မရပါ — Admin/TrustPay/Official အမည်များ မသုံးပါနှင့်။'),
  'signInToSell': ('Sign in to sell an account',
      'အကောင့် ရောင်းရန် ဝင်ရောက်ပေးပါ'),
  'signInToBuy': ('Sign in to buy', 'ဝယ်ရန် ဝင်ရောက်ပေးပါ'),
  'cannotBuyOwnAccount': ('You cannot buy your own account',
      'ကိုယ့်အကောင့်ကို ကိုယ်တိုင် ဝယ်လို့ မရပါ'),
  'accountUnavailable': ('This account is no longer available',
      'ဒီအကောင့် မရတော့ပါ'),
  'markSold': ('Mark sold', 'ရောင်းပြီးဟု မှတ်ရန်'),
  'deleteListing': ('Delete', 'ဖျက်ရန်'),
  'deleteListingConfirmTitle': ('Delete this listing?',
      'ဒီ Listing ကို ဖျက်မလား?'),
  'deleteListingConfirmBody': ('This cannot be undone.',
      'ပြန်လုပ်လို့ မရတော့ပါ။'),
  'listingDeleted': ('Listing deleted', 'Listing ဖျက်ပြီးပြီ'),
  'listingStatusActive': ('For sale', 'ရောင်းရန်'),
  'listingStatusReserved': ('Reserved', 'ချန်ထားပြီး'),
  'listingStatusSold': ('Sold', 'ရောင်းပြီး'),
  'yourListing': ('Your listing', 'သင့် Listing'),
  'accountEscrowNote': (
      'Pay the total to Admin Gary (KPay) first. After Admin confirms, the seller sends the account details in this chat.',
      'စုစုပေါင်းကို Admin Gary (KPay) ထံ အရင် ပေးချေပါ။ Admin အတည်ပြုပြီးမှ ရောင်းသူက အကောင့် အချက်အလက်ကို ဒီ chat မှာ ပို့ပေးပါမယ်။'),
  'monetization': ('Monetization', 'Monetization'),
  'gameAccountTab': ('Game Accounts', 'ဂိမ်း အကောင့်'),
  // Full handover checklist (Gary 2026-12-17): shown as a
  // system line in every account escrow chat. Buyer confirms
  // only after every step — then Admin releases the money.
  'handoverChecklist': ('Handover checklist', 'အကောင့် လွှဲပြောင်း စစ်ရန်'),
  'accountSecureNote': (
      'Buyer checklist — confirm only after ALL steps:\n'
      '1. Change the email; change recovery email + recovery phone to yours.\n'
      '2. Change the password.\n'
      '3. Re-link 2FA/Authenticator to your phone; save new backup codes.\n'
      '4. Log out all other devices.\n'
      '5. Check linked Google/Facebook/Apple/TikTok/game accounts; remove what you do not need.\n'
      '6. YouTube/Facebook Page: check the Owner/Admin role is yours and the seller has no role left.\n'
      '7. Check no payment method, personal info or linked apps remain.\n'
      '8. Only then write "Account received, everything changed" here — Admin then pays the seller.\n'
      'Seller: give account details only in this chat; do not take the account back or change the password before the buyer confirms; remove your payment/personal info first.\n'
      'Security: never give an OTP code to anyone, including Admin. Do not confirm before changing email/password/2FA — confirming releases the money.',
      'ဝယ်သူ စစ်ရန် — အကုန်ပြီးမှ confirm လုပ်ပါ:\n'
      '1. Email ကို ကိုယ့် email ပြောင်းပါ။ Recovery email နဲ့ recovery phone ကိုလည်း ကိုယ့်ဟာ ပြောင်းပါ။\n'
      '2. Password အသစ် ပြောင်းပါ။\n'
      '3. 2FA/Authenticator ကို ကိုယ့်ဖုန်းနဲ့ အသစ် ပြန်ချိတ်ပါ။ Backup code အသစ် ထုတ်ပြီး သိမ်းပါ။\n'
      '4. Logged-in devices အားလုံးကို Log out all devices လုပ်ပါ။\n'
      '5. ချိတ်ထားတဲ့ Google/Facebook/Apple/TikTok/game account တွေကို စစ်ပြီး မလိုတာ ဖြုတ်ပါ။\n'
      '6. YouTube/Facebook Page ဆိုရင် Owner/Admin role က ကိုယ့်ဆီ ရောက်ပြီလား၊ seller role ကျန်သေးလား စစ်ပါ။\n'
      '7. Payment method၊ ကိုယ်ရေးအချက်အလက်နဲ့ linked app တွေ ကျန်သေးလား စစ်ပါ။\n'
      '8. အကုန်ပြီးမှ "Account ရပြီ၊ အကုန် ပြောင်းပြီးပြီ" လို့ ဒီမှာ ရေးပါ — ပြီးမှ Admin က seller ကို ငွေ လွှဲပါမယ်။\n'
      'ရောင်းသူ: အကောင့် အချက်အလက်ကို ဒီ chat ထဲမှာပဲ ပေးပါ။ Buyer confirm မလုပ်ခင် account ပြန်မယူပါနဲ့၊ password မပြောင်းပါနဲ့။ ကိုယ့် payment/ကိုယ်ရေးအချက်အလက် ပါရင် အရင် ဖယ်ထားပါ။\n'
      'လုံခြုံရေး: OTP code ကို Admin အပါအဝင် ဘယ်သူ့ကိုမှ မပေးပါနဲ့။ Email/password/2FA မပြောင်းရသေးဘဲ confirm မလုပ်ပါနဲ့ — confirm ပြီးရင် ငွေ release လုပ်ပါမယ်။'),
};
