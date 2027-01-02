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
      'Escrow (ကြားခံငွေထိန်းသိမ်းမှု) နဲ့ ကာကွယ်ထားတဲ့ လုံခြုံတဲ့ P2P အရောင်းအဝယ်။'),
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
  'escrowProtected': ('Escrow Protected', 'Escrow (ကြားခံငွေထိန်းသိမ်းမှု) ကာကွယ်မှု'),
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
  'sellMargin': ('Sell margin % (e.g. 2 = 2%)', 'ရောင်းဈေး margin % (ဥပမာ 2 = 2%)'),
  'buyMargin': ('Buy margin % (e.g. 2 = 2%)', 'ဝယ်ဈေး margin % (ဥပမာ 2 = 2%)'),
  'floatingPriceHelp': (
      'Type the price you want. It will move with the reference rate automatically.',
      'သင်လိုချင်တဲ့ ဈေးနှုန်းကိုပဲ ထည့်ပါ။ Reference နှုန်းပြောင်းရင် သင့်ဈေးလည်း အလိုအလျောက် လိုက်ပြောင်းမယ်။'),
  'floatingPreviewInvalid': (
      'Enter a price in the allowed range to see your prices.',
      'သင့်ဈေးကို မြင်ရရန် ခွင့်ပြုအပိုင်းအခြားအတွင်း ဈေးထည့်ပါ။'),
  'priceAllowedRange': ('Allowed', 'ခွင့်ပြုဈေး'),
  'minAmount': ('Min order amount', 'Order ပမာဏ အနည်းဆုံး'),
  'maxAmount': ('Max order amount', 'Order ပမာဏ အများဆုံး'),
  'amountRangeTitle': ('Order amount range', 'Order ပမာဏ အပိုင်းအခြား'),
  'amountNote': (
      'How much one order can be — this is an amount, not a price.',
      'Order တစ်ခု၏ ပမာဏပါ — ဈေးနှုန်း မဟုတ်ပါ။'),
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
  'chatEscrow': ('Chat & Escrow', 'ချက်နှင့် Escrow (ကြားခံငွေထိန်းသိမ်းမှု)'),
  'escrowOrder': ('Escrow Order', 'Escrow (ကြားခံငွေထိန်းသိမ်းမှု) အော်ဒါ'),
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
  'payToEscrow': ('Pay to Escrow', 'Escrow (ကြားခံငွေထိန်းသိမ်းမှု) သို့ ပေးချေရန်'),
  'sendToEscrow': ('Send to Escrow', 'Escrow (ကြားခံငွေထိန်းသိမ်းမှု) သို့ ပို့ရန်'),
  'payTo': ('Pay to KPay (Escrow)', 'KPay (Escrow (ကြားခံငွေထိန်းသိမ်းမှု)) သို့ ပေးချေရန်'),
  'receiveViaKpay': ('Receive via KPay', 'KPay ဖြင့် လက်ခံရရှိမည်'),
  'demoPaid': ('Demo: payment simulated. Escrow confirmed.',
      'Demo: ပေးချေမှု အစမ်းလုပ်ပြီး။ Escrow (ကြားခံငွေထိန်းသိမ်းမှု) အတည်ပြုပြီး။'),
  'orderCreated': ('Order created', 'အော်ဒါ ဖန်တီးပြီး'),
  'buyerPaid': ('Buyer paid to escrow', 'ဝယ်သူ Escrow (ကြားခံငွေထိန်းသိမ်းမှု) သို့ ပေးချေပြီး'),
  'youSentToEscrow': ('You sent to escrow', 'သင် Escrow (ကြားခံငွေထိန်းသိမ်းမှု) သို့ ပို့ပြီး'),
  'escrowConfirmed': ('Escrow confirmed', 'Escrow (ကြားခံငွေထိန်းသိမ်းမှု) အတည်ပြုပြီး'),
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
      'Price confirmed. Buyer may now pay Admin — Admin will send the KPay number in this chat.',
      'ဈေး အတည်ပြုပြီးပါပြီ။ ဝယ်သူက Admin ထံ ငွေ ပေးချေနိုင်ပါပြီ — KPay နံပါတ်ကို Admin က ဒီ chat မှာ ပို့ပေးပါမယ်။'),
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
    'Only tap after you have sent the money to Admin. After this, the order will not auto-cancel.',
    'Admin ထံ ငွေ လွှဲပြီးမှသာ နှိပ်ပါ။ ဒီနောက်ပိုင်း အော်ဒါ အလိုအလျောက် ပယ်ဖျက်မည် မဟုတ်ပါ။'),
  'stepPaidDone': (
    'Buyer has paid. Admin will confirm receipt.',
    'ဝယ်သူ ငွေလွှဲပြီးပါပြီ။ Admin က ငွေရကြောင်း အတည်ပြုပေးပါမည်။'),
  'stepPaymentReceived': ('Payment received', 'ငွေရပြီ'),
  'stepPaymentReceivedBody': (
    'Only tap after the money has arrived. The agent/seller will then send.',
    'ငွေ ရောက်ပြီးမှသာ နှိပ်ပါ။ ပြီးရင် Agent/ရောင်းသူက ပို့ပေးပါမည်။'),
  'stepPaymentReceivedDone': (
    'Admin received the payment. Agent/seller, please send now.',
    'Admin ငွေ ရပြီးပါပြီ။ Agent/ရောင်းသူ အခု ပို့ပေးပါ။'),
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
    'Only tap after you have handed over the account details on a private messenger (Telegram, Facebook or Viber) — never in this app chat.',
    'private messenger (Telegram, Facebook, Viber) မှာ အကောင့် အချက်အလက်တွေ လွှဲပြီးမှသာ နှိပ်ပါ — ဒီ App chat ထဲမှာ လုံးဝ မပို့ပါနဲ့။'),
  'stepAccountHandedOverDone': (
    'Seller has handed over the account. Buyer, secure it with the checklist, then confirm receipt.',
    'ရောင်းသူ အကောင့် လွှဲပြီးပါပြီ။ ဝယ်သူ checklist အတိုင်း လုံခြုံအောင်လုပ်ပြီး ရကြောင်း အတည်ပြုပေးပါ။'),
  'stepReceived': ('Received', 'ရပြီ'),
  'stepReceivedBody': (
    'Only tap after you have received and checked everything. This completes the order and releases the escrow.',
    'အားလုံး ရပြီး စစ်ပြီးမှသာ နှိပ်ပါ။ အော်ဒါ ပြီးဆုံးပြီး escrow (ကြားခံငွေထိန်းသိမ်းမှု) ငွေ ထုတ်ပေးပါမည်။'),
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
  'priceRangeTitle': (
      'Price pause range (optional)', 'ဈေးရပ်မည့် အပိုင်းအခြား (မထည့်လည်း ရ)'),
  'priceFloor': ('Lowest price', 'အနိမ့်ဆုံး ဈေး'),
  'priceCeiling': ('Highest price', 'အမြင့်ဆုံး ဈေး'),
  'boundsNote': (
      'This is a price range, not an order amount. Both your buy and sell prices must be inside it. If the floating price moves outside it, the listing pauses until it comes back. Clear both for no pause range.',
      'ဒါက ဈေးနှုန်း အပိုင်းအခြားပါ၊ order ပမာဏ မဟုတ်ပါ။ ဝယ်ဈေး၊ ရောင်းဈေး နှစ်ခုလုံး ဒီအတွင်း ရှိရမယ်။ Floating ဈေး အပြင်ရောက်ရင် Listing ခေတ္တရပ်ပြီး ပြန်ဝင်မှ ပြန်ဖွင့်ပါမယ်။ မရပ်စေချင်ရင် နှစ်ခုလုံး ဖျက်ထားပါ။'),
  'boundsError': ('Min price must be below max price, both above 0',
      'အနိမ့်ဆုံး ဈေးက အမြင့်ဆုံးထက် နည်းပြီး နှစ်ခုလုံး 0 ထက် ကြီးရမယ်'),
  'boundsContainError': (
      'Your buy and sell prices must both be inside this price range, or the listing pauses at once. Widen the range or clear both.',
      'ဝယ်ဈေး၊ ရောင်းဈေး နှစ်ခုလုံး ဒီဈေး အပိုင်းအခြားအတွင်း ရှိရမယ်၊ မဟုတ်ရင် Listing တန်းပိတ်သွားမယ်။ အပိုင်းအခြား ချဲ့ပါ၊ ဒါမှမဟုတ် နှစ်ခုလုံး ဖျက်ပါ။'),
  'boundsResetNote': (
      'The old price range did not contain your prices, so it kept this listing paused. It has been reset to a wide range — Save to unpause.',
      'အရင် ဈေး အပိုင်းအခြားက မင်းဈေးတွေ မပါလို့ Listing ပိတ်နေတာပါ။ ကျယ်တဲ့ အပိုင်းအခြား ပြောင်းပေးထားတယ် — သိမ်းလိုက်ရင် ပြန်ဖွင့်မယ်။'),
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
  // an open order; Admin then resolves it.
  'raiseDispute': ('Raise dispute', 'အငြင်းပွားမှု တင်ရန်'),
  'disputeConfirmTitle': ('Raise a dispute?', 'အငြင်းပွားမှု တင်မလား?'),
  'disputeConfirmBody': (
    'Only raise a dispute after payment. Admin will review this order and decide. The order will not auto-cancel while disputed. Explain the problem in the chat.',
    'ငွေ ပေးချေပြီးမှသာ အငြင်းပွားမှု တင်ပါ။ Admin က ဒီအော်ဒါကို စစ်ပြီး ဆုံးဖြတ်ပေးပါမယ်။ အငြင်းပွားနေချိန် အော်ဒါ အလိုအလျောက် ပယ်ဖျက်မည် မဟုတ်ပါ။ ပြဿနာကို chat မှာ ရှင်းပြပေးပါ။'),
  'disputeRaised': (
    'Dispute raised. Admin will review this order.',
    'အငြင်းပွားမှု တင်ပြီးပါပြီ။ Admin က ဒီအော်ဒါကို စစ်ပေးပါမယ်။'),
  // Admin dispute resolution (re-audit 2026-12-20): distinct
  // outcomes — completed releases/marks sold, cancelled and
  // refunded return an account listing to active.
  'resolveDispute': ('Resolve dispute (Admin)', 'အငြင်းပွားမှု ဆုံးဖြတ်ရန် (Admin)'),
  'resolveCompleted': ('Complete — release escrow', 'ပြီးစီးရန် — escrow (ကြားခံငွေထိန်းသိမ်းမှု) ထုတ်ပေးရန်'),
  'resolveCompletedAccount': (
      'Complete — mark account sold', 'ပြီးစီးရန် — အကောင့် ရောင်းပြီးဟု မှတ်ရန်'),
  'resolveCompletedBody': (
    'Complete this order and release the escrow to the agent/seller?',
    'ဒီအော်ဒါကို ပြီးစီးပြီး escrow (ကြားခံငွေထိန်းသိမ်းမှု) ငွေကို Agent/ရောင်းသူထံ ထုတ်ပေးမလား?'),
  'resolveCompletedAccountBody': (
    'Complete this order? The account is marked sold and the escrow is released to the seller.',
    'ဒီအော်ဒါကို ပြီးစီးမလား? အကောင့်ကို ရောင်းပြီးဟု မှတ်ပြီး escrow (ကြားခံငွေထိန်းသိမ်းမှု) ငွေကို ရောင်းသူထံ ထုတ်ပေးပါမယ်။'),
  'resolveCancelled': ('Cancel order', 'အော်ဒါ ပယ်ဖျက်ရန်'),
  'resolveCancelledAccount': (
      'Cancel — listing returns', 'ပယ်ဖျက်ရန် — Listing ပြန်တက်မယ်'),
  'resolveCancelledBody': (
    'Cancel this order without completing it?',
    'ဒီအော်ဒါကို မပြီးစီးဘဲ ပယ်ဖျက်မလား?'),
  'resolveCancelledAccountBody': (
    'Cancel this order? The account listing returns to active for sale.',
    'ဒီအော်ဒါကို ပယ်ဖျက်မလား? အကောင့် Listing က ရောင်းရန် ပြန်တက်လာပါမယ်။'),
  'resolveRefunded': ('Refund buyer', 'ဝယ်သူကို ငွေပြန်အမ်းရန်'),
  'resolveRefundedAccount': (
      'Refund — listing returns', 'ငွေပြန်အမ်းရန် — Listing ပြန်တက်မယ်'),
  'resolveRefundedBody': (
    'Mark this order refunded to the buyer?',
    'ဒီအော်ဒါကို ဝယ်သူထံ ငွေပြန်အမ်းပြီးဟု မှတ်မလား?'),
  'resolveRefundedAccountBody': (
    'Refund the buyer? The account listing returns to active for sale.',
    'ဝယ်သူကို ငွေပြန်အမ်းမလား? အကောင့် Listing က ရောင်းရန် ပြန်တက်လာပါမယ်။'),
  'adminCancelOrder': ('Cancel order (Admin)', 'အော်ဒါ ပယ်ဖျက်ရန် (Admin)'),
  'orderCancelled': ('Order cancelled', 'အော်ဒါ ပယ်ဖျက်ပြီးပါပြီ'),
  'orderRefunded': ('Order refunded', 'အော်ဒါ ငွေပြန်အမ်းပြီးပါပြီ'),
  'reserveNetworkError': (
    'Could not reach the server. Check your connection and try again — do not pay yet.',
    'Server ကို ဆက်သွယ်မရပါ။ Connection စစ်ပြီး ထပ်စမ်းကြည့်ပါ — ငွေ မပေးချေပါနှင့်ဦး။'),
  'trustPayUser': ('TrustPay user', 'TrustPay အသုံးပြုသူ'),
  'tapToViewImage': ('Tap to view image', 'ပုံကြည့်ရန် နှိပ်ပါ'),
  'statusCancelled': ('Cancelled', 'ပယ်ဖျက်ပြီး'),
  'statusRefunded': ('Refunded', 'ငွေပြန်အမ်းပြီး'),
  // Chat participants & notification
  'you': ('You', 'သင်'),
  'adminLabel': ('Admin', 'Admin'),
  'adminWillSendKpay': (
      'Admin will send the KPay number in this chat',
      'Admin က ဒီ chat ထဲမှာ KPay နံပါတ် ပို့ပေးပါမယ်'),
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
      'Your application is under review. Admin will approve it soon.',
      'သင့်လျှောက်လွှာကို စစ်ဆေးနေပါတယ်။ Admin က မကြာခင် အတည်ပြုပေးပါမယ်။'),
  'applicationApproved': ('Application approved',
      'လျှောက်လွှာ အတည်ပြုပြီး'),
  'applicationRejected': ('Application rejected',
      'လျှောက်လွှာ ပယ်ချခံရသည်'),
  'applicationStatus': ('Application status', 'လျှောက်လွှာ အခြေအနေ'),
  'pendingApplications': ('Pending applications',
      'စောင့်ဆိုင်းနေသော လျှောက်လွှာများ'),
  'approvedAgents': ('Approved agents', 'အတည်ပြုပြီး Agent များ'),
  'greenMark': ('Green mark', 'အစိမ်းအမှတ်'),
  'grantGreenMark': ('Grant green mark', 'အစိမ်းအမှတ် တပ်ရန်'),
  'removeGreenMark': ('Remove green mark', 'အစိမ်းအမှတ် ဖြုတ်ရန်'),
  'greenMarkGranted': ('Green mark granted', 'အစိမ်းအမှတ် တပ်ပြီးပြီ'),
  'greenMarkRemoved': ('Green mark removed', 'အစိမ်းအမှတ် ဖြုတ်ပြီးပြီ'),
  'agentsFinance': ('Agents', 'Agent များ'),
  'tradingVolume': ('Volume', 'ရောင်းဝယ်ပမာဏ'),
  'feeGenerated': ('Fee (1%)', 'အခ (1%)'),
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
      'Ask Admin about the current Boost price in the Boost chat.',
      'လက်ရှိ Boost ဈေးကို Boost chat မှာ Admin ကို မေးပါ။'),
  'boostRequestedNote': (
      'Boost requested. Admin will contact you.',
      'Boost တောင်းပြီးပြီ။ Admin က ဆက်သွယ်ပါမယ်။'),
  'signInWithGoogle': ('Sign in with Google', 'Google ဖြင့် ဝင်ရောက်ရန်'),
  'signInToContinue': ('Sign in to continue',
      'ဆက်လုပ်ရန် ဝင်ရောက်ပေးပါ'),
  // Home CTA (Gary 2026-12-29): sign-in must be findable on
  // Home itself — new arrivals may never open another tab.
  'homeSignInTitle': ('Start trading safely', 'လုံခြုံစွာ စတင်ရောင်းဝယ်ပါ'),
  'homeSignInBody': (
      'Sign in to buy, sell and trade with Escrow protection.',
      'Escrow (ကြားခံငွေထိန်းသိမ်းမှု) အကာအကွယ်နဲ့ ဝယ်ရောင်းလုပ်ရန် ဝင်ရောက်ပါ။'),
  'homeAgentApplyBody': (
      'Trade as a merchant and post your own listings.',
      'Merchant အနေနဲ့ ရောင်းဝယ်ပြီး ကိုယ့် Listing ကိုယ် တင်ပါ။'),
  'homeAgentDashboardBody': (
      'Manage your listings and incoming orders.',
      'သင့် Listing များနဲ့ ဝင်လာသော အော်ဒါများကို စီမံပါ။'),
  'homeAdminPanelBody': (
      'Manage orders, agents and platform queues.',
      'အော်ဒါများ၊ Agent များနဲ့ Platform queue များကို စီမံပါ။'),
  // Home merchant hero (Gary 2026-12-30): replaces the Ads
  // placeholder at the top of Home while merchants are recruited.
  'homeMerchantTitle': (
      'Become a merchant, earn income',
      'Merchant လုပ်ပြီး ဝင်ငွေ ရှာပါ'),
  'homeMerchantEarnings': (
      'The buyer pays the 1% fee — you receive the full amount.',
      'Fee ၁% ကို ဝယ်သူ ပေးတယ် — သင် အပြည့် ရတယ်။'),
  'homeGoogleSignIn': ('Google', 'Google'),
  // Onboarding choice after sign-in (Gary 2026-12-30).
  'onboardingQuestion': (
      'Do you want to be a merchant, or just use TrustPay?',
      'Merchant လုပ်မှာလား၊ ငွေလွှဲသုံးမှာလား?'),
  'onboardingMerchant': ('Become a merchant', 'Merchant လုပ်မယ်'),
  'onboardingMerchantSub': (
      'Apply as an agent and earn from your listings.',
      'Agent လျှောက်ပြီး Listing ကနေ ဝင်ငွေ ရှာမယ်။'),
  'onboardingUser': ('Just use TrustPay', 'ငွေလွှဲသုံးမယ်'),
  'onboardingUserSub': (
      'Buy, sell and trade with Escrow protection.',
      'Escrow (ကြားခံငွေထိန်းသိမ်းမှု) နဲ့ ဝယ်ရောင်းလုပ်မယ်။'),
  'homeAgentApplyShort': ('Apply as agent', 'Agent လျှောက်ရန်'),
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
  'help': ('Help & Support', 'အကူအညီနှင့် Support'),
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
  'finance': ('Finance', 'ဘဏ္ဍာရေး'),
  'feesPaid': ('Fees paid (1%)', 'ပေးခဲ့သော အခ (1%)'),
  'cancelledOrders': ('Cancelled / refunded', 'ပယ်ဖျက် / ပြန်အမ်း'),
  'monthlySummary': ('Monthly summary', 'လအလိုက် အကျဉ်းချုပ်'),
  'successRate': ('Success rate', 'အောင်မြင်နှုန်း'),
  'agentSold': ('Sold to buyers', 'ဝယ်သူထံ ရောင်းချ'),
  'agentBought': ('Bought from sellers', 'ရောင်းသူထံမှ ဝယ်ယူ'),
  'moneyTrades': ('Money transfers', 'ငွေလွှဲများ'),
  'accountTrades': ('Account trades', 'အကောင့် အရောင်းအဝယ်များ'),
  'currencySplit': ('By currency', 'ငွေကြေးအလိုက်'),
  'financeSignIn': ('Sign in to see your finance dashboard.',
      'ဘဏ္ဍာရေး dashboard ကြည့်ရန် ဝင်ရောက်ပါ။'),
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
      'TrustPay is a P2P escrow platform. Your money stays with Admin, the escrow holder, until the trade is confirmed — so you cannot be scammed.',
      'TrustPay က P2P escrow (ကြားခံငွေထိန်းသိမ်းမှု) platform ဖြစ်ပါတယ်။ အရောင်းအဝယ် အတည်ပြုပြီးမှသာ ငွေကို လွှဲပေးတာမို့ လိမ်မခံရပါဘူး — အဲဒီအချိန်အထိ ငွေက escrow (ကြားခံငွေထိန်းသိမ်းမှု) ကိုင်သူ Admin ထံမှာ ရှိနေပါတယ်။'),
  'appVersion': ('Version 0.1.0', 'ဗားရှင်း 0.1.0'),
  // Help
  'howEscrowWorks': ('How escrow works', 'Escrow (ကြားခံငွေထိန်းသိမ်းမှု) က ဘယ်လို အလုပ်လုပ်လဲ'),
  'howEscrowWorksBody': (
      '1. Pick a listing and place an order.\n2. Send the payment to Admin with KPay — Admin will send the KPay number in the chat.\n3. Admin confirms the payment and tells the agent to send the money.\n4. You receive the money. If anything goes wrong, Admin holds the money until it is sorted out.',
      '၁။ Listing ရွေးပြီး အော်ဒါ တင်ပါ။\n၂။ Admin ထံ KPay နဲ့ ပေးချေပါ — KPay နံပါတ်ကို Admin က chat ထဲမှာ ပို့ပေးပါမယ်။\n၃။ Admin က ငွေရတာ အတည်ပြုပြီး agent ကို ငွေပို့ခိုင်းပါမယ်။\n၄။ သင် ငွေ လက်ခံရရှိပါမယ်။ တစ်ခုခု မှားယွင်းရင် Admin က ငွေ ကိုင်ထားပြီး ဖြေရှင်းပေးပါမယ်။'),
  'howToBuy': ('How to buy', 'ဘယ်လို ဝယ်မလဲ'),
  'howToBuyBody': (
      'Go to Marketplace, pick a currency and a listing, enter the amount and confirm. The order opens a chat with the agent and Admin.',
      'Marketplace မှာ ငွေကြေးနဲ့ Listing ရွေးပြီး ပမာဏ ထည့်ကာ အတည်ပြုပါ။ အော်ဒါက agent နဲ့ Admin ပါတဲ့ chat ကို ဖွင့်ပေးပါမယ်။'),
  'howToSell': ('How to sell', 'ဘယ်လို ရောင်းမလဲ'),
  'howToSellBody': (
      'Go to Marketplace, switch to Sell, pick a listing, enter the amount and confirm. The agent sends you the money after Admin confirms the trade.',
      'Marketplace မှာ Sell ကို ပြောင်းပြီး Listing ရွေးကာ ပမာဏ ထည့်ပြီး အတည်ပြုပါ။ Admin က အရောင်းအဝယ် အတည်ပြုပြီးမှ agent က သင့်ကို ငွေပို့ပါမယ်။'),
  'escrowFeeTitle': ('The 1% fee', '1% အခ'),
  'escrowFeeBody': (
      'Every trade costs a 1% escrow fee on the exchange value. You always see the fee and the total before you confirm.',
      'အရောင်းအဝယ်တိုင်းမှာ လဲလှယ်တန်ဖိုးရဲ့ 1% အခ ကောက်ပါတယ်။ အတည်ပြုခင် အခနဲ့ စုစုပေါင်းကို အမြဲ မြင်ရပါမယ်။'),
  'paymentsManualTitle': ('Payments are manual', 'ပေးချေမှုက လူကိုယ်တိုင် လုပ်ရပါတယ်'),
  'paymentsManualBody': (
      'There is no automatic payment inside the app. You pay Admin with KPay, and the agent sends the money the same way. Admin will send the KPay number in the chat — never send money to a KPay number from anyone else.',
      'App ထဲမှာ အလိုအလျောက် ပေးချေမှု မရှိပါ။ Admin ကို KPay နဲ့ ပေးချေပြီး agent ကလည်း အဲဒီလိုပဲ ငွေပို့ပါတယ်။ KPay နံပါတ်ကို Admin က chat ထဲမှာ ပို့ပေးပါမယ် — တခြားသူ့ရဲ့ KPay နံပါတ်ကို ငွေ လုံးဝ မပို့ပါနဲ့။'),
  'needMoreHelp': ('Still need help?', 'နောက်ထပ် အကူအညီ လိုသေးလား'),
  'needMoreHelpBody': (
      'Message Admin in any order chat.',
      'အော်ဒါ chat တစ်ခုခုမှာ Admin ကို စာပို့ပါ။'),
  // Boost
  'whatIsBoost': ('What is Boost?', 'Boost ဆိုတာ ဘာလဲ'),
  'whatIsBoostBody': (
      'Boost is paid promotion for merchants. A boosted merchant\'s listings appear at the top of the homepage, so buyers see them first and the merchant sells more easily.',
      'Boost ဆိုတာ merchant တွေအတွက် ငွေပေးကြော်ငြာခြင်း ဖြစ်ပါတယ်။ Boost လုပ်ထားတဲ့ merchant ရဲ့ Listing တွေက ပင်မစာမျက်နှာရဲ့ အပေါ်ဆုံးမှာ ပေါ်ပြီး ဝယ်သူတွေ အရင်ဆုံး မြင်ရတာမို့ merchant က ပိုလွယ်လွယ်ရောင်းရပါတယ်။'),
  'boostPriceTitle': ('How much does Boost cost?', 'Boost က ဘယ်လောက် ကျလဲ'),
  'boostPriceBody': (
      'Boost pricing is set by Admin. There is no fixed price in the app — tap the button below and ask Admin about the current Boost price.',
      'Boost ဈေးကို Admin က သတ်မှတ်ပါတယ်။ App ထဲမှာ သတ်မှတ်ဈေး မရှိပါ — အောက်က ခလုတ်ကို နှိပ်ပြီး လက်ရှိ Boost ဈေးကို Admin ကို မေးပါ။'),
  'boostNextStep': ('How to get Boost', 'Boost ဘယ်လို ရမလဲ'),
  'boostNextStepBody': (
      'Tap “Chat with Admin” below and ask about Boost. Admin will tell you the current price and turn it on for your listings.',
      'အောက်က “Admin နဲ့ စကားပြောရန်” ခလုတ်ကို နှိပ်ပြီး Boost အကြောင်း မေးပါ။ Admin က လက်ရှိဈေးကို ပြောပြပြီး သင့် Listing တွေအတွက် ဖွင့်ပေးပါမယ်။'),
  // Boost Admin chat (Gary 2026-12-28).
  'boostChatButton': ('Chat with Admin', 'Admin နဲ့ စကားပြောရန်'),
  'boostChatTitle': ('Boost chat with Admin', 'Admin နဲ့ Boost chat'),
  'boostChats': ('Boost chats', 'Boost chat များ'),
  'boostChatIntro': (
      'Ask Admin about Boost price and payment here. Never share an OTP, password or PIN.',
      'Boost ဈေးနဲ့ ပေးချေမှုအကြောင်း ဒီမှာ Admin ကို မေးပါ။ OTP, password, PIN ကို လုံးဝ မပို့ပါနဲ့။'),
  'boostChatEmpty': (
      'No messages yet. Write to Admin below.',
      'စာ မရှိသေးပါ။ အောက်မှာ Admin ကို စာရေးပို့ပါ။'),
  'boostChatHint': ('Write about Boost…', 'Boost အကြောင်း ရေးပါ…'),
  'signInToBoostChat': (
      'Sign in to chat with Admin about Boost',
      'Boost အကြောင်း Admin နဲ့ စကားပြောရန် ဝင်ရောက်ပေးပါ'),
  'noBoostChats': ('No Boost chats yet', 'Boost chat မရှိသေးပါ'),
  'boostChatLoadFailed': (
      'Could not load this chat. Please reopen it.',
      'ဒီ chat ကို ဖွင့်လို့ မရပါ။ ပြန်ဖွင့်ကြည့်ပါ။'),
  // Wallet
  'walletNoBalance': ('No in-app balance', 'App ထဲမှာ လက်ကျန်ငွေ မရှိပါ'),
  'walletNoBalanceBody': (
      'TrustPay does not hold a balance for you in the app. Every payment is made manually with KPay to Admin, who holds the money in escrow until the trade is confirmed.',
      'TrustPay က App ထဲမှာ သင့်အတွက် လက်ကျန်ငွေ မကိုင်ထားပါ။ ပေးချေမှုတိုင်းကို Admin ထံ KPay နဲ့ လူကိုယ်တိုင် ပေးချေရပြီး၊ အရောင်းအဝယ် အတည်ပြုပြီးမှ ငွေ လွှဲပေးပါတယ်။'),
  'walletFeeTitle': ('Escrow fee: 1%', 'Escrow (ကြားခံငွေထိန်းသိမ်းမှု) အခ: 1%'),
  'walletFeeBody': (
      'Every trade costs a 1% fee on the exchange value. The fee and the total are shown before you confirm any order.',
      'အရောင်းအဝယ်တိုင်းမှာ လဲလှယ်တန်ဖိုးရဲ့ 1% အခ ကောက်ပါတယ်။ အော်ဒါ အတည်ပြုခင် အခနဲ့ စုစုပေါင်းကို ပြပေးပါတယ်။'),
  'walletHowToPay': ('How to pay', 'ဘယ်လို ပေးချေမလဲ'),
  'walletHowToPayBody': (
      'Place an order in the Marketplace. Admin will send the KPay number in the order chat — send the exact total shown on the order, then confirm in the chat.',
      'Marketplace မှာ အော်ဒါ တင်ပါ။ Admin က KPay နံပါတ်ကို အော်ဒါ chat ထဲမှာ ပို့ပေးပါမယ် — အော်ဒါမှာ ပြထားတဲ့ စုစုပေါင်း အတိအကျကို ပို့ပြီး chat မှာ အတည်ပြုပေးပါ။'),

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
  'listingTextNotAllowed': (
      'Title/description must not mention Admin, TrustPay or KPay',
      'ခေါင်းစဉ်/အသေးစိတ်မှာ Admin, TrustPay, KPay မထည့်ရပါ'),
  // Report listing (audit M3)
  'reportListing': ('Report listing', 'Listing ကို တိုင်ကြားရန်'),
  'reportReasonHint': ('Why are you reporting this? (optional)',
      'ဘာကြောင့် တိုင်ကြားတာလဲ? (မထည့်လည်း ရသည်)'),
  'reportSent': ('Report sent. Admin will review it.',
      'တိုင်ကြားချက် ပို့ပြီးပါပြီ။ Admin က စစ်ပေးပါမယ်။'),
  'signInToReport': ('Sign in to report a listing',
      'Listing တိုင်ကြားရန် ဝင်ရောက်ပေးပါ'),
  // Admin queues (re-audit: reports/orderFlags were write-only)
  'reportsQueue': ('Listing reports', 'Listing တိုင်ကြားချက်များ'),
  'orderFlagsQueue': ('Order flags', 'အော်ဒါ သတိပေးချက်များ'),
  'noReports': ('No open reports', 'ဖွင့်ထားသော တိုင်ကြားချက် မရှိပါ'),
  'noOrderFlags': ('No unacknowledged order flags',
      'မစစ်ရသေးသော အော်ဒါ သတိပေးချက် မရှိပါ'),
  'markResolved': ('Mark resolved', 'ဖြေရှင်းပြီးဟု မှတ်ရန်'),
  'reportResolved': ('Report marked resolved',
      'တိုင်ကြားချက်ကို ဖြေရှင်းပြီးဟု မှတ်ပြီးပြီ'),
  'acknowledge': ('Acknowledge', 'စစ်ပြီးဟု မှတ်ရန်'),
  'flagAcknowledged': ('Order flag acknowledged',
      'အော်ဒါ သတိပေးချက်ကို စစ်ပြီးဟု မှတ်ပြီးပြီ'),
  'reporter': ('Reporter', 'တိုင်ကြားသူ'),
  'listingIdLabel': ('Listing', 'Listing'),
  'orderIdLabel': ('Order', 'အော်ဒါ'),
  'reason': ('Reason', 'အကြောင်းရင်း'),
  'noReasonGiven': ('No reason given', 'အကြောင်းရင်း မပေးထားပါ'),
  'openOrder': ('Open order', 'အော်ဒါ ဖွင့်ရန်'),
  // Reserved display names (audit H4)
  'nameNotAllowed': (
    'This name is not allowed — do not use Admin/TrustPay/Official names.',
    'ဒီအမည် သုံးလို့ မရပါ — Admin/TrustPay/Official အမည်များ မသုံးပါနှင့်။'),
  // Edit display name (Gary 2026-12-22)
  'editName': ('Edit name', 'အမည် ပြင်ရန်'),
  'displayName': ('Display name', 'ပြသမည့် အမည်'),
  'displayNameNote': (
    'This name shows on your listings and in escrow chat.',
    'ဒီအမည်က သင့် Listing တွေနဲ့ Escrow (ကြားခံငွေထိန်းသိမ်းမှု) chat မှာ ပြပါမယ်။'),
  'nameTooShort': (
    'Name must be at least 2 characters.',
    'အမည်က အနည်းဆုံး စာလုံး ၂ လုံး ရှိရပါမယ်။'),
  'nameTooLong': (
    'Name must be at most 40 characters.',
    'အမည်က စာလုံး ၄၀ ထက် မပိုရပါ။'),
  'nameUpdated': ('Name updated', 'အမည် ပြင်ပြီးပါပြီ'),
  'nameUpdateFailed': (
    'Could not update your name. Please try again.',
    'အမည် ပြင်လို့ မရပါ။ ထပ်စမ်းကြည့်ပါ။'),
  'save': ('Save', 'သိမ်းရန်'),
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
      'Pay the total to Admin (KPay) first. After Admin confirms, the seller sends the account details on a private messenger (Telegram, Facebook or Viber) — never in this app chat. Only the handed-over / checked confirmation goes in this chat.',
      'စုစုပေါင်းကို Admin (KPay) ထံ အရင် ပေးချေပါ။ Admin အတည်ပြုပြီးမှ ရောင်းသူက အကောင့် အချက်အလက်ကို private messenger (Telegram, Facebook, Viber) မှာ ပို့ပေးပါမယ် — ဒီ App chat ထဲမှာ လုံးဝ မပို့ပါနဲ့။ လွှဲပြီးပြီ / စစ်ပြီးပြီ အတည်ပြုချက်ကိုပဲ ဒီ chat မှာ ရေးပါ။'),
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
      'Seller: give account details only on a private messenger (Telegram, Facebook or Viber) — never send passwords or account details in this app chat; write only the handed-over confirmation here; do not take the account back or change the password before the buyer confirms; remove your payment/personal info first.\n'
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
      'ရောင်းသူ: အကောင့် အချက်အလက်ကို private messenger (Telegram, Facebook, Viber) မှာပဲ ပေးပါ — password နဲ့ အကောင့် အချက်အလက်ကို ဒီ App chat ထဲမှာ လုံးဝ မပို့ပါနဲ့။ လွှဲပြီးပြီ ဆိုတဲ့ အတည်ပြုချက်ကိုပဲ ဒီမှာ ရေးပါ။ Buyer confirm မလုပ်ခင် account ပြန်မယူပါနဲ့၊ password မပြောင်းပါနဲ့။ ကိုယ့် payment/ကိုယ်ရေးအချက်အလက် ပါရင် အရင် ဖယ်ထားပါ။\n'
      'လုံခြုံရေး: OTP code ကို Admin အပါအဝင် ဘယ်သူ့ကိုမှ မပေးပါနဲ့။ Email/password/2FA မပြောင်းရသေးဘဲ confirm မလုပ်ပါနဲ့ — confirm ပြီးရင် ငွေ release လုပ်ပါမယ်။'),
  // Privacy Policy + Terms of Use (legal_screen.dart).
  // Content must stay accurate to the real escrow model:
  // Admin holds the money, 1% fee, manual KPay payment,
  // money orders expire in 30 min / account orders in 2 hours
  // before payment, dispute after payment, deletion requests
  // go to Admin in an order chat. No KPay number here.
  'privacyPolicy': ('Privacy Policy', 'ကိုယ်ရေးအချက်အလက် မူဝါဒ'),
  'termsOfUse': ('Terms of Use', 'အသုံးပြုမှု စည်းကမ်းများ'),
  'legalUpdated': (
      'Last updated: 21 December 2026',
      'နောက်ဆုံး အပ်ဒိတ်: ၂၁ ဒီဇင်ဘာ ၂၀၂၆'),
  'privacyUpdated': (
      'Last updated: 28 December 2026',
      'နောက်ဆုံး အပ်ဒိတ်: ၂၈ ဒီဇင်ဘာ ၂၀၂၆'),
  'pvWhatTitle': ('What TrustPay is', 'TrustPay ဆိုတာ ဘာလဲ'),
  'pvWhatBody': (
      'TrustPay is a peer-to-peer escrow service run by Admin. Buyers and agents/sellers trade money transfers and game or monetized accounts, and Admin holds the payment in escrow until the trade is confirmed. This policy explains what data the app collects and why.',
      'TrustPay က Admin ကိုယ်တိုင် ကိုင်တွယ်တဲ့ P2P escrow (ကြားခံငွေထိန်းသိမ်းမှု) ဝန်ဆောင်မှု ဖြစ်ပါတယ်။ ဝယ်သူတွေနဲ့ Agent/ရောင်းသူတွေက ငွေလွှဲနဲ့ game/monetized အကောင့်တွေကို ရောင်းဝယ်ကြပြီး၊ အရောင်းအဝယ် အတည်ပြုပြီးတဲ့အထိ ငွေကို Admin က escrow (ကြားခံငွေထိန်းသိမ်းမှု) အနေနဲ့ ကိုင်ထားပေးပါတယ်။ ဒီမူဝါဒက App က ဘယ်အချက်အလက်တွေကို ဘာကြောင့် စုဆောင်းလဲဆိုတာ ရှင်းပြထားပါတယ်။'),
  'pvCollectTitle': (
      'Data we collect', 'စုဆောင်းသော အချက်အလက်များ'),
  'pvCollectBody': (
      '• Google profile: when you sign in with Google we store your name, email address, profile photo link and your TrustPay role (user, agent or admin).\n'
      '• Agent application: the name, contact (phone or Telegram) and currencies you submit, if you apply to be an agent.\n'
      '• Listings: agent listings (name, currency, prices, amounts) and account listings (title, description, price and any image link you add).\n'
      '• Orders: the listing, amounts, rate, 1% fee, total, status and the buyer and agent/seller of each order.\n'
      '• Chat: messages you send in an order chat, with your name and role in that trade.\n'
      '• Notifications: a push-notification token for your device/browser, plus basic device info (platform, browser user-agent, installed-app or browser). If you connect Telegram, your Telegram link (chat and username) is stored so alerts can reach you there.\n'
      '• Reports and pings: listing reports you send and order-chat ping records.\n'
      '• Support and Boost messages: the category and message you send in the support form, and messages in your Boost chat with Admin, with your name and email, so Admin can reply.\n'
      '• On your device only: your language choice and unread-message markers.\n'
      'Payments are manual and outside the app (for example KPay to Admin). TrustPay does not collect your bank or KPay password, PIN or OTP codes — never share those with anyone, including Admin.',
      '• Google profile: Google နဲ့ ဝင်ရောက်တဲ့အခါ သင့်အမည်၊ email၊ profile ပုံ link နဲ့ TrustPay role (user, agent, admin) ကို သိမ်းပါတယ်။\n'
      '• Agent လျှောက်လွှာ: Agent လျှောက်ရင် တင်သွင်းတဲ့ အမည်၊ ဆက်သွယ်ရန် (ဖုန်း သို့မဟုတ် Telegram) နဲ့ ငွေကြေးများ။\n'
      '• Listing များ: Agent listing (အမည်၊ ငွေကြေး၊ ဈေး၊ ပမာဏ) နဲ့ အကောင့် listing (ခေါင်းစဉ်၊ အသေးစိတ်၊ ဈေးနဲ့ သင်ထည့်တဲ့ ပုံ link)။\n'
      '• အော်ဒါများ: Listing၊ ပမာဏ၊ နှုန်း၊ 1% အခ၊ စုစုပေါင်း၊ အခြေအနေနဲ့ အော်ဒါတစ်ခုချင်းရဲ့ ဝယ်သူနဲ့ Agent/ရောင်းသူ။\n'
      '• Chat: အော်ဒါ chat မှာ သင်ပို့တဲ့ စာတွေနဲ့ အဲဒီအရောင်းအဝယ်မှာ သင့်အမည်နဲ့ role။\n'
      '• အကြောင်းကြားချက်: သင့်ဖုန်း/browser အတွက် push notification token နဲ့ အခြေခံ device အချက်အလက် (platform၊ browser user-agent၊ installed app လား browser လား)။ Telegram ချိတ်ရင် အကြောင်းကြားချက်ပို့နိုင်အောင် Telegram link (chat နဲ့ username) ကို သိမ်းပါတယ်။\n'
      '• တိုင်ကြားချက်နဲ့ ping: သင်ပို့တဲ့ listing တိုင်ကြားချက်တွေနဲ့ အော်ဒါ chat ping မှတ်တမ်းတွေ။\n'
      '• Support နဲ့ Boost စာများ: Admin ပြန်ဖြေနိုင်အောင် support form မှာ ပို့တဲ့ အမျိုးအစား၊ စာနဲ့ Admin နဲ့ Boost chat မှာ ပို့တဲ့ စာများ၊ သင့်အမည်၊ email။\n'
      '• သင့် device မှာပဲ: ဘာသာစကား ရွေးချယ်မှုနဲ့ မဖတ်ရသေးတဲ့ စာ အမှတ်အသားတွေ။\n'
      'ပေးချေမှုက App အပြင်မှာ လူကိုယ်တိုင် လုပ်ရပါတယ် (ဥပမာ Admin ထံ KPay)။ TrustPay က သင့်ဘဏ်/KPay password၊ PIN၊ OTP code တွေကို မစုဆောင်းပါ — Admin အပါအဝင် ဘယ်သူ့ကိုမှ မပေးပါနဲ့။'),
  'pvUseTitle': (
      'How data is used and who sees it',
      'အချက်အလက် သုံးပုံနဲ့ မြင်ရသူများ'),
  'pvUseBody': (
      'Data is used only to run TrustPay: showing listings, creating orders, escrow chat, confirming payments, sending order notifications, handling disputes and reports, and preventing scams. We do not sell your personal data.\n'
      'Listings are public in the app: other users see the agent/seller name, prices and listing details. Your email is not shown as your public name. An order chat is visible only to its three participants: the buyer, the agent/seller and Admin. A Boost chat is visible only to you and Admin. Admin can see all orders and chats to run escrow and resolve disputes. Anything you write in a chat — including payment or account details you choose to share — is visible to the other participants, so never put passwords, OTP codes or account details in chat. Account details are handed over on a private messenger (Telegram, Facebook or Viber) after Admin confirms payment; only the handed-over / checked confirmation goes in the app chat, and the buyer changes everything immediately.\n'
      'TrustPay runs on Google Firebase (sign-in, database, push notifications). If you connect Telegram, order alerts are also sent through Telegram. Those providers process data under their own policies.',
      'အချက်အလက်ကို TrustPay လည်ပတ်ဖို့ပဲ သုံးပါတယ်: listing ပြရန်၊ အော်ဒါဖန်တီးရန်၊ escrow (ကြားခံငွေထိန်းသိမ်းမှု) chat၊ ငွေပေးချေမှု အတည်ပြုရန်၊ အော်ဒါ အကြောင်းကြားချက်ပို့ရန်၊ အငြင်းပွားမှုနဲ့ တိုင်ကြားချက်များ ကိုင်တွယ်ရန်နဲ့ လိမ်လည်မှု ကာကွယ်ရန်။ သင့်ကိုယ်ရေးအချက်အလက်ကို မရောင်းပါ။\n'
      'Listing တွေက App ထဲမှာ public ဖြစ်ပါတယ်: တခြားအသုံးပြုသူတွေက Agent/ရောင်းသူ အမည်၊ ဈေးနဲ့ listing အသေးစိတ်ကို မြင်ရပါတယ်။ သင့် email ကို public အမည်အဖြစ် မပြပါ။ အော်ဒါ chat ကို ပါဝင်သူ သုံးဦးပဲ မြင်ရပါတယ်: ဝယ်သူ၊ Agent/ရောင်းသူနဲ့ Admin။ Boost chat ကို သင်နဲ့ Admin ပဲ မြင်ရပါတယ်။ Escrow (ကြားခံငွေထိန်းသိမ်းမှု) ကိုင်တွယ်ဖို့နဲ့ အငြင်းပွားမှု ဖြေရှင်းဖို့ Admin က အော်ဒါနဲ့ chat အားလုံးကို မြင်နိုင်ပါတယ်။ Chat မှာ သင်ရေးသမျှ — ပေးချေမှု သို့မဟုတ် အကောင့် အချက်အလက် ပါဝင်ပါတယ် — ကို တခြားပါဝင်သူတွေ မြင်ရတာမို့ password/OTP code နဲ့ အကောင့် အချက်အလက်တွေကို chat မှာ လုံးဝ မထည့်ပါနဲ့။ Admin ငွေရတာ အတည်ပြုပြီးမှ အကောင့် အချက်အလက်ကို private messenger (Telegram, Facebook, Viber) မှာ လွှဲပေးပြီး၊ လွှဲပြီးပြီ / စစ်ပြီးပြီ အတည်ပြုချက်ကိုပဲ App chat မှာ ရေးရပါမယ်။ ဝယ်သူက အကုန် ချက်ချင်း ပြောင်းရပါမယ်။\n'
      'TrustPay က Google Firebase (ဝင်ရောက်ခြင်း၊ database၊ push notification) ပေါ်မှာ လည်ပတ်ပါတယ်။ Telegram ချိတ်ရင် အော်ဒါ အကြောင်းကြားချက်ကို Telegram ကနေလည်း ပို့ပါတယ်။ အဲဒီ provider တွေက သူတို့မူဝါဒနဲ့ အချက်အလက်ကို ကိုင်တွယ်ပါတယ်။'),
  'pvRetentionTitle': (
      'How long data is kept', 'အချက်အလက် သိမ်းထားချိန်'),
  'pvRetentionBody': (
      'Your profile, listings, orders and chats are kept while your account is in use and afterwards as the trade record — they are needed if a dispute or scam report comes later, and orders and chats are not auto-deleted. Listing reports and chat pings carry an expiry of about 30 days. A Telegram connect code expires in about 15 minutes. A push token stays until it is replaced or you ask for deletion. Language and unread markers stay on your device until you clear the app/browser data.',
      'သင့် profile၊ listing၊ အော်ဒါနဲ့ chat တွေကို အကောင့် သုံးနေချိန်နဲ့ နောက်ပိုင်းမှာ အရောင်းအဝယ် မှတ်တမ်းအဖြစ် သိမ်းထားပါတယ် — နောက်မှ အငြင်းပွားမှု သို့မဟုတ် လိမ်လည်မှု တိုင်ကြားချက် လာရင် လိုအပ်ပြီး၊ အော်ဒါနဲ့ chat ကို အလိုအလျောက် မဖျက်ပါ။ Listing တိုင်ကြားချက်နဲ့ chat ping တွေက ရက် ၃၀ ခန့်မှာ သက်တမ်းကုန်ပါတယ်။ Telegram ချိတ်ဆက်မှု code က ၁၅ မိနစ်ခန့်မှာ သက်တမ်းကုန်ပါတယ်။ Push token က အစားထိုးခံရတဲ့အထိ သို့မဟုတ် ဖျက်ရန် တောင်းတဲ့အထိ ရှိနေပါတယ်။ ဘာသာစကားနဲ့ မဖတ်ရသေးတဲ့ အမှတ်အသားတွေက App/browser data မရှင်းမချင်း သင့် device မှာ ရှိနေပါတယ်။'),
  'pvDeleteTitle': (
      'Your choices and deleting your data',
      'သင့်ရွေးချယ်မှုနဲ့ အချက်အလက် ဖျက်ခြင်း'),
  'pvDeleteBody': (
      'You can sign out at any time, disconnect Telegram in Profile, turn off browser notifications, and delete your own account listings. To ask for your account and personal data to be deleted, message Admin in any order chat from the signed-in account. Admin will verify it is your account and delete your profile, notification tokens and Telegram link. Order and chat records may be kept where they are needed for an open dispute, scam prevention or trade records, and messages already seen by other participants cannot be taken back. If you have no order chat, sign in first so Admin can verify which account is yours.',
      'အချိန်မရွေး sign out လုပ်နိုင်ပါတယ်၊ Profile မှာ Telegram ဖြုတ်နိုင်ပါတယ်၊ browser notification ပိတ်နိုင်ပါတယ်၊ ကိုယ့်အကောင့် listing ကို ဖျက်နိုင်ပါတယ်။ အကောင့်နဲ့ ကိုယ်ရေးအချက်အလက် ဖျက်ရန် တောင်းချင်ရင် ဝင်ရောက်ထားတဲ့ အကောင့်ကနေ အော်ဒါ chat တစ်ခုခုမှာ Admin ကို စာပို့ပါ။ Admin က သင့်အကောင့် ဟုတ်မဟုတ် စစ်ပြီး profile၊ notification token နဲ့ Telegram link ကို ဖျက်ပေးပါမယ်။ ဖွင့်ထားတဲ့ အငြင်းပွားမှု၊ လိမ်လည်မှု ကာကွယ်မှု သို့မဟုတ် အရောင်းအဝယ် မှတ်တမ်းအတွက် လိုအပ်ရင် အော်ဒါနဲ့ chat မှတ်တမ်းကို ဆက်သိမ်းထားနိုင်ပြီး၊ တခြားပါဝင်သူတွေ မြင်ပြီးသား စာတွေကို ပြန်ယူလို့ မရပါ။ အော်ဒါ chat မရှိရင် Admin က ဘယ်အကောင့် သင့်ဟာလဲ စစ်နိုင်အောင် အရင် ဝင်ရောက်ပေးပါ။'),
  'pvContactTitle': ('Questions', 'မေးခွန်းများ'),
  'pvContactBody': (
      'For any privacy question, message Admin in an order chat. This policy may be updated as TrustPay changes; the date above shows the latest version.',
      'ကိုယ်ရေးအချက်အလက်နဲ့ ပတ်သက်တဲ့ မေးခွန်းရှိရင် အော်ဒါ chat မှာ Admin ကို စာပို့ပါ။ TrustPay ပြောင်းလဲတာနဲ့အမျှ ဒီမူဝါဒကို အပ်ဒိတ်လုပ်နိုင်ပါတယ်။ အပေါ်က ရက်စွဲက နောက်ဆုံးဗားရှင်း ဖြစ်ပါတယ်။'),
  'tmEscrowTitle': ('How escrow works',
      'Escrow (ကြားခံငွေထိန်းသိမ်းမှု) အလုပ်လုပ်ပုံ'),
  'tmEscrowBody': ('TrustPay is a P2P escrow service. Admin is the escrow holder for every trade:\n\n1. The buyer places an order. The agent/seller must confirm the price first — do NOT pay before that confirmation.\n\n2. After confirmation, the buyer pays Admin manually (KPay). Admin sends the KPay number in the order chat — never pay a number sent by anyone else, and never pay outside the order chat.\n\n3. After Admin confirms the payment arrived, the agent sends the foreign currency (how and where is the agent\'s own business).\n\n4. The buyer checks everything and, only after receiving the money, taps Received. Only then is the money held by Admin released to the agent.\n\nThere is no in-app balance and no automatic payment. Keep the whole trade inside the order chat.',
      'TrustPay က P2P escrow (ကြားခံငွေထိန်းသိမ်းမှု) ဝန်ဆောင်မှု ဖြစ်ပါတယ်။ အရောင်းအဝယ်တိုင်းမှာ Admin က ကြားခံငွေ ကိုင်သူ ဖြစ်ပါတယ်:\n\n၁။ ဝယ်သူက အော်ဒါ တင်ပါတယ်။ Agent/ရောင်းသူက ဈေးကို အရင် အတည်ပြုရပါမယ် — အတည်မပြုခင် ငွေ လုံးဝ မပေးချေပါနဲ့။\n\n၂။ အတည်ပြုပြီးမှ ဝယ်သူက Admin ထံ လူကိုယ်တိုင် (KPay) ပေးချေပါတယ်။ KPay နံပါတ်ကို Admin က အော်ဒါ chat ထဲမှာ ပို့ပေးပါမယ် — တခြားသူ ပို့တဲ့ နံပါတ်ကို လုံးဝ မပေးချေပါနဲ့၊ အော်ဒါ chat အပြင်မှာလည်း မပေးချေပါနဲ့။\n\n၃။ Admin က ငွေရတာ အတည်ပြုပြီးမှ Agent က နိုင်ငံခြားငွေ ပို့ပါမယ် (ဘယ်လို၊ ဘယ်နေရာက ပို့ပို့ Agent ကိစ္စ ဖြစ်ပါတယ်)။\n\n၄။ ဝယ်သူက အားလုံး စစ်ပြီး ငွေလက်ခံရရှိမှ ရပြီ ခလုတ်ကို နှိပ်ရပါမယ်။ အဲဒီအခါမှသာ Admin ထိန်းသိမ်းထားသောငွေကို Agent ထံ ထုတ်ပေးပါတယ်။\n\nApp ထဲမှာ လက်ကျန်ငွေ မရှိပါ၊ အလိုအလျောက် ပေးချေမှုလည်း မရှိပါ။ အရောင်းအဝယ် တစ်ခုလုံးကို အော်ဒါ chat ထဲမှာပဲ ထားပါ။'),
  'tmFeeTitle': ('The 1% escrow fee',
      '1% escrow (ကြားခံငွေထိန်းသိမ်းမှု) အခ'),
  'tmFeeBody': ('Every trade costs a 1% escrow fee on the exchange value — for money transfers and account trades alike. The rate, amount, fee and total are shown on the order card before you confirm it it, and the price is locked when the order is placed. Boost is separate paid promotion for merchants. Its price is set by Admin and there is no fixed price in the app.',
      'အရောင်းအဝယ်တိုင်းမှာ လဲလှယ်တန်ဖိုးရဲ့ 1% escrow (ကြားခံငွေထိန်းသိမ်းမှု) အခ ကောက်ပါတယ် — ငွေလွှဲနဲ့ အကောင့် အရောင်းအဝယ် နှစ်ခုလုံးမှာ ဖြစ်ပါတယ်။ နှုန်း၊ ပမာဏ၊ အခနဲ့ စုစုပေါင်းကို အတည်မပြုခင် အော်ဒါကတ်မှာ ပြပေးပြီး၊ အော်ဒါ တင်လိုက်တာနဲ့ ဈေး lock ဖြစ်သွားပါတယ်။ Boost က merchant တွေအတွက် သီးခြား ငွေပေးကြော်ငြာခြင်း ဖြစ်ပါတယ်။ ဈေးကို Admin က သတ်မှတ်ပြီး App ထဲမှာ သတ်မှတ်ဈေး မရှိပါ။'),
  'tmExpiryTitle': ('Order expiry and rejection',
      'အော်ဒါ သက်တမ်းကုန်ခြင်းနဲ့ ပယ်ချခြင်း'),
  'tmExpiryBody': ('An unpaid order does not stay open forever: money orders expire after 30 minutes and account orders after 2 hours if they are not completed in time, and the order closes automatically. Once the buyer has paid, the order does NOT auto-cancel — it closes only when Admin closes, completes, cancels or refunds it. Do not pay an expired or rejected order. Place a new order instead.',
      'ငွေမပေးချေရသေးတဲ့ အော်ဒါက အမြဲ ဖွင့်မနေပါ: ငွေလွှဲအော်ဒါက မိနစ် ၃၀၊ အကောင့်အော်ဒါက ၂ နာရီ အတွင်း မပြီးရင် သက်တမ်းကုန်ပြီး အော်ဒါ အလိုအလျောက် ပိတ်ပါမယ်။ ဝယ်သူ ငွေပေးချေပြီးရင် အော်ဒါက အလိုအလျောက် မပယ်ဖျက်တော့ပါ — Admin က ပိတ်၊ ပြီးစီး၊ ပယ်ဖျက် သို့မဟုတ် ပြန်အမ်းလုပ်မှသာ ပိတ်ပါမယ်။ သက်တမ်းကုန် သို့မဟုတ် ပယ်ချထားတဲ့ အော်ဒါကို ငွေ မပေးချေပါနဲ့။ အော်ဒါ အသစ် ပြန်တင်ပါ။'),
  'tmDisputeTitle': ('Disputes',
      'အငြင်းပွားမှုများ'),
  'tmDisputeBody': ('If something goes wrong after payment, raise a dispute from the order and explain the problem in the chat. Admin reviews the order and chat and decides: complete the trade and release the escrow, cancel it, or refund the buyer. While an order is disputed it does not auto-cancel. Admin\'s decision on the escrow is final within TrustPay. Before payment there is no dispute — the exits are agent rejection, buyer cancellation or expiry.',
      'ငွေပေးချေပြီးမှ တစ်ခုခု မှားယွင်းရင် အော်ဒါကနေ အငြင်းပွားမှု တင်ပြီး chat မှာ ပြဿနာကို ရှင်းပြပါ။ Admin က အော်ဒါနဲ့ chat ကို စစ်ပြီး ဆုံးဖြတ်ပေးပါမယ်: အရောင်းအဝယ် ပြီးစီးပြီး escrow (ကြားခံငွေထိန်းသိမ်းမှု) ထုတ်ပေးရန်၊ ပယ်ဖျက်ရန် သို့မဟုတ် ဝယ်သူကို ပြန်အမ်းရန်။ အငြင်းပွားနေချိန် အော်ဒါက အလိုအလျောက် မပယ်ဖျက်ပါ။ Escrow (ကြားခံငွေထိန်းသိမ်းမှု) နဲ့ ပတ်သက်တဲ့ Admin ရဲ့ ဆုံးဖြတ်ချက်က TrustPay အတွင်းမှာ နောက်ဆုံး ဖြစ်ပါတယ်။ ငွေမပေးချေခင်မှာ အငြင်းပွားမှု မရှိပါ — Agent ပယ်ချခြင်း၊ ဝယ်သူ ပယ်ဖျက်ခြင်း သို့မဟုတ် သက်တမ်းကုန်ခြင်းပဲ ရှိပါတယ်။'),
  'tmAccountTitle': ('Game and monetized accounts',
      'Game နဲ့ monetized အကောင့်များ'),
  'tmAccountBody': ('Anyone can publish an account listing directly. The buyer pays Admin first, and only after Admin confirms does the seller hand over the account details on a private messenger of their choice (for example Telegram, Facebook or Viber). Do not send account passwords or details in the app chat. Write only the confirmation — handed over, checked — in the app chat. Before tapping Received, the buyer must secure the account with the in-app handover checklist (recovery email/phone, password, 2FA and backup codes, log out all devices, linked accounts and Owner/Admin roles) and check it carefully themselves. Only confirm when sure: Admin releases the money only after the buyer confirms, and once released it cannot be undone and the Admin team is not responsible. Sellers must not take the account back, change the password after handover, or sell accounts they do not own. Admin may delete unsuitable listings.',
      'အကောင့် listing တွေက လူတိုင်းတိုက်ရိုက် တင်နိုင်ပါတယ်။ ဝယ်သူက Admin ထံ အရင်ငွေ ပေးချေပြီး၊ Admin အတည်ပြုပြီးမှသာ ရောင်းသူက အကောင့် အချက်အလက်ကို ကြိုက်နှစ်သက်ရာ private messenger (ဥပမာ - Telegram, Facebook, Viber) မှာ လွှဲပြောင်းပေးရမှာ ဖြစ်ပါတယ်။ အကောင့် password နဲ့ အချက်အလက်တွေကို App chat ထဲမှာ မပို့ပါနဲ့။ လွှဲပြီးပြီ၊ စစ်ပြီးပြီ ဆိုတဲ့ အတည်ပြုချက်ကိုပဲ App chat ထဲမှာ ရေးပါ။ ဝယ်သူက ရပြီ မနှိပ်ခင် App ထဲက လွှဲပြောင်း checklist အတိုင်း အကောင့်ကို လုံခြုံအောင် လုပ်ရပါမယ် (recovery email/phone၊ password၊ 2FA နဲ့ backup code၊ device အားလုံး log out၊ ချိတ်ထားတဲ့ အကောင့်နဲ့ Owner/Admin role) ကိုယ်တိုင် သေချာစစ်ပါ။ သေချာပြီဆိုမှ အတည်ပြုကို နှိပ်ပါ။ ဝယ်သူ အတည်ပြုမှ Admin ငွေ ထုတ်ပေးမှာ ဖြစ်ပါတယ်။ ငွေထုတ်ပေးပြီးမှ တစ်ခုခုဖြစ်ရင် ပြန်လုပ်လို့ မရပါ။ Admin team က တာဝန်မယူပါ။ မိမိဝယ်ထားတဲ့အကောင့်ကို သေချာစွာ စစ်ဆေးပြီးမှ အတည်ပြုပါ။ ရောင်းသူက အကောင့်ကို ပြန်မယူရ၊ လွှဲပြီးမှ password မပြောင်းရ၊ ကိုယ်မပိုင်တဲ့ အကောင့် မရောင်းရပါ။ Admin က မသင့်တော်တဲ့ listing ကို ဖျက်နိုင်ပါတယ်။'),
  'tmRulesTitle': ('Rules and safety',
      'စည်းကမ်းနဲ့ လုံခြုံရေး'),
  'tmRulesBody': ('• Never share an OTP code, password or PIN with anyone, including Admin. Admin will never ask for them.\n• Only pay the KPay number Admin sends in your order chat. A number from anyone else is a scam — even if the name looks like Admin or TrustPay.\n• Do not impersonate Admin, TrustPay or another user, fake payment proof, or take a TrustPay trade outside escrow to avoid the escrow fee. If you trade outside escrow and are scammed, it has nothing to do with TrustPay.\n• Agents set their own prices. Reference/street rates in the app are a guide only, not a guaranteed trading rate. Check the locked rate and total before you confirm.\n• Admin may cancel orders, delete listings, reject agent applications and remove users who break these rules.\n• Making sure the information you provide is correct, and following the law, is your responsibility.',
      '• OTP code၊ password၊ PIN ကို Admin အပါအဝင် ဘယ်သူ့ကိုမှ မပေးပါနဲ့။ Admin က ဘယ်တော့မှ မတောင်းပါ။\n• သင့်အော်ဒါ chat ထဲမှာ Admin ပို့တဲ့ KPay နံပါတ်ကိုပဲ ပေးချေပါ။ တခြားသူ့ နံပါတ်က လိမ်လည်မှု ဖြစ်ပါတယ် — အမည်က Admin သို့မဟုတ် TrustPay လို ဖြစ်နေရင်တောင် ဖြစ်ပါတယ်။\n• Admin၊ TrustPay သို့မဟုတ် တခြားအသုံးပြုသူ အယောင်မဆောင်ရ၊ ငွေပေးချေမှု အထောက်အထား အတု မလုပ်ရ၊ ကြားခံငွေထိန်းသိမ်းအခ ရှောင်ဖို့ TrustPay အရောင်းအဝယ်ကို escrow (ကြားခံငွေထိန်းသိမ်းမှု) အပြင်မှာ မလုပ်ရ။ အပြင်မှာ လုပ်၍ အလိမ်ခံရလျှင် TrustPay နှင့် လုံးဝ မသက်ဆိုင်တာကို သိထားရပါမယ်။\n• Agent တွေက ကိုယ့်ဈေး ကိုယ်သတ်မှတ်ပါတယ်။ App ထဲက reference/လမ်းပေါက်ဈေးက လမ်းညွှန်သာ ဖြစ်ပြီး အာမခံထားတဲ့ ရောင်းဝယ်နှုန်း မဟုတ်ပါ။ အတည်မပြုခင် lock ဖြစ်တဲ့ နှုန်းနဲ့ စုစုပေါင်းကို စစ်ပါ။\n• Admin က အော်ဒါ ပယ်ဖျက်ခြင်း၊ listing ဖျက်ခြင်း၊ Agent လျှောက်လွှာ ပယ်ချခြင်းနဲ့ စည်းကမ်းချိုးတဲ့ အသုံးပြုသူကို ဖယ်ရှားခြင်း လုပ်နိုင်ပါတယ်။\n• သင်ပေးတဲ့ အချက်အလက်တွေ မှန်ကန်ဖို့နဲ့ ဥပဒေ လိုက်နာဖို့က သင့်တာဝန် ဖြစ်ပါတယ်။'),
  'tmContactTitle': ('Contact and changes',
      'ဆက်သွယ်ရန်နဲ့ ပြောင်းလဲမှုများ'),
  'tmContactBody': ('For help, a dispute or any question about these terms, message the Admin Team in the support form. These terms may be updated as TrustPay changes. The date above shows the latest version, and continuing to use TrustPay means you accept the current terms and the Privacy Policy.',
      'အကူအညီ၊ အငြင်းပွားမှု သို့မဟုတ် ဒီစည်းကမ်းနဲ့ ပတ်သက်တဲ့ မေးခွန်းရှိရင် support form မှာ Admin Team ကို စာပို့ပါ။ TrustPay ပြောင်းလဲတာနဲ့အမျှ ဒီစည်းကမ်းကို အပ်ဒိတ်လုပ်နိုင်ပါတယ်။ အပေါ်က ရက်စွဲက နောက်ဆုံးဗားရှင်း ဖြစ်ပြီး၊ TrustPay ကို ဆက်သုံးခြင်းက လက်ရှိ စည်းကမ်းနဲ့ ကိုယ်ရေးအချက်အလက် မူဝါဒကို လက်ခံခြင်း ဖြစ်ပါတယ်။'),

  // Support form tab (Gary 2026-12-21).
  'support': ('Support', 'Support'),
  'supportTitle': ('Support form', 'Support form'),
  'supportIntro': ('Message the Admin Team. We reply in the app / order chat — never share an OTP, password or PIN here.', 'Admin Team ကို စာပို့ပါ။ App / အော်ဒါ chat မှာ ပြန်ဖြေပါမယ် — OTP, password, PIN ကို ဒီမှာ လုံးဝ မပို့ပါနဲ့။'),
  'supportCategory': ('Category', 'အမျိုးအစား'),
  'supportCatGeneral': ('General question', 'အထွေထွေ မေးခွန်း'),
  'supportCatOrder': ('Order problem', 'အော်ဒါ ပြဿနာ'),
  'supportCatPayment': ('Payment', 'ငွေပေးချေမှု'),
  'supportCatAccount': ('Account trade', 'အကောင့် အရောင်းအဝယ်'),
  'supportCatAgent': ('Agent / listing', 'Agent / listing'),
  'supportCatOther': ('Other', 'အခြား'),
  'supportMessage': ('Your message', 'သင့်စာ'),
  'supportMessageHint': ('Write your problem clearly…', 'ပြဿနာကို ရှင်းရှင်း ရေးပါ…'),
  'supportOpen': ('Message Admin Team', 'Admin Team ကို စာပို့ရန်'),
  'supportClose': ('Close form', 'Form ပိတ်ရန်'),
  'supportSend': ('Send to Admin Team', 'Admin Team ထံ ပို့ရန်'),
  'supportSent': ('Sent. The Admin Team will review it.', 'ပို့ပြီးပါပြီ။ Admin Team က စစ်ပေးပါမယ်။'),
  'supportFailed': ('Could not send. Please try again.', 'ပို့လို့ မရပါ။ ထပ်ကြိုးစားပါ။'),
  'supportTooShort': ('Please write a little more.', 'နည်းနည်း ပိုရေးပေးပါ။'),
  'signInToSupport': ('Sign in to message the Admin Team', 'Admin Team ကို စာပို့ရန် ဝင်ရောက်ပေးပါ'),
  'mySupportMessages': ('My messages', 'ကျွန်ုပ်၏ စာများ'),
  'noSupportMessages': ('No support messages yet', 'Support စာ မရှိသေးပါ'),
  'supportQueue': ('Support messages', 'Support စာများ'),
  'noSupportQueue': ('No open support messages', 'ဖွင့်ထားသော support စာ မရှိပါ'),
  'supportResolved': ('Support message marked resolved', 'Support စာကို ဖြေရှင်းပြီးဟု မှတ်ပြီးပြီ'),
  'statusOpen': ('Open', 'ဖွင့်ထား'),
  'statusResolved': ('Resolved', 'ဖြေရှင်းပြီး'),
};
