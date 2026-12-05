# TrustPay marketing plan — simple version

Prepared 2026-12-04 evening (Asia/Bangkok) for Gary, who said he is stressed
because he doesn't know the marketing strategy.

**One-line idea:** TrustPay doesn't sell USD or accounts. It sells
"လိမ်မခံရဘူး" — your money sits with escrow (Gary / KPay) until you
confirm you got what you paid for. Everything else is proof of that.

## Important — what is true right now

- The app is **demo only**: mock merchants, mock rates, mock chat.
  No backend, no Firebase, no real KPay, no live link yet
  (push still blocked on Gary's GitHub repo link).
- The 5 real-app screenshots from 2026-12-04 19:01 are in
  `~/workspace/your_files/trustpay-screenshots/`:
  home.png, marketplace.png, escrow.png, profile.png, home-myanmar.png
- Demo names/rates in the screenshots (Ko Aung, USD 100 = 454,500 MMK
  at 4500 + 1% fee) are **examples only**. Do not present them as real
  merchants or a live rate.
- So marketing this week is **not** "come and trade now".
  It is: recruit real merchants + collect a waitlist, then launch.

## Phase 1 — This week: get 3–5 real merchants (no ads, no money yet)

Gary already knows the flow; he just needs people he trusts first.

1. List 5 people Gary already knows who already trade USD / game
   accounts / monetized accounts — friends, Telegram/Facebook contacts.
   Message them 1-to-1, don't post publicly yet.
2. Offer the first 3–5 merchants **free Boost for the first month**
   (Boost = their name on the homepage, not a product listing).
   In return they agree to: reply fast, honour the escrow steps,
   and let Gary use their first completed trade as a testimonial.
3. Ask each one: which market do you trade in most, what rate do you
   normally give, and are your first users mostly Android or iPhone?
   That last answer also settles the notification order
   (PWA first vs APK sooner) — see `notifications-plan.md`.
4. Decide Boost price **before** launch. Not decided yet — Gary to pick,
   e.g. a flat monthly price per merchant, not per listing.
5. Make a simple waitlist: a Telegram group/channel or a Google Form
   link. One place where interested buyers can join and wait.

Done = 3 real merchants said yes + a waitlist link exists.

## Phase 2 — Launch post (use the real screenshots)

Post only after Phase 1 has at least 3 real merchants, and after the
GitHub Pages live link exists (needs the repo link first).
Until then, use the screenshots with the words "coming soon / demo".

Post in this order, one post per day, not all at once:

**Post 1 — the problem (use home.png):**
> ငွေလွှဲတိုင်း၊ game acc ဝယ်တိုင်း လိမ်ခံရမှာကြောက်နေလား?
> TrustPay မှာ ငွေကို အရင် escrow ထားတယ်။
> ပစ္စည်းရမှ merchant ကို ငွေလွှဲပေးတယ်။ မရရင် ပြန်ရတယ်။
> USD 100 ဥပမာ — 450,000 + 1% fee 4,500 = 454,500 MMK။
> (Demo ပုံပါ — launching soon)

**Post 2 — how it works (use escrow.png):**
> ၁) Merchant ရွေး → ၂) Chat မှာ deal ညှိ → ၃) KPay escrow ကို ငွေလွှဲ
> → ၄) Merchant ပို့ → ၅) လက်ခံပြီဆိုမှ ငွေထုတ်
> အဆင့် ၅ ဆင့်လုံး app ထဲမှာ မြင်ရတယ်။

**Post 3 — merchants wanted (use marketplace.png):**
> Merchant တွေ — homepage မှာ Boost လုပ်ချင်လား?
> ပထမ ၃–၅ ယောက် အခမဲ့ Boost ၁ လ။ စိတ်ဝင်စားရင် DM လာပါ။

Where to post — Gary to pick ONE first, not all three:
Facebook (groups/pages where USD + game-acc trading already happens),
Telegram (channels/groups Gary is already in), or TikTok (short video
of the screenshots with voiceover). Start where his buyers already are.

## Phase 3 — After the first 10 real trades

- Ask every happy buyer for one line + a screenshot of the completed
  order (with amounts hidden if they want). Post 1 testimonial at a time.
- Only then spend on ads, and only a small test: boost Post 1 to people
  interested in USD exchange / game accounts, for 2–3 days, and count
  how many joined the waitlist — not how many liked it.
- Keep the fee story simple everywhere: **1% escrow fee only**.
  No hidden fee, no rate inside the Ads card.

## What NOT to do

- Don't take real money / real KPay payments until the backend exists.
  The current app cannot hold real escrow state.
- Don't advertise demo merchants as real, or the demo rate as today's rate.
- Don't pay for ads before 3 real merchants and a waitlist exist —
  ads would send people to a demo with nothing to buy.
- Don't launch all 3 markets with separate campaigns. One trust message
  for all 3: money, game accounts, monetized accounts.

## Decisions Gary still needs to make

1. First channel: Facebook / Telegram / TikTok — which one?
2. First 3–5 merchants: who are they (names Gary already knows)?
3. Boost price after the free first month?
4. Notification order: PWA first, or APK sooner if first users are
   mostly Android? (asked 2026-12-04, still unconfirmed)

## Checklist — this weekend

- [ ] Write down 5 merchant names Gary already knows
- [ ] Message them 1-to-1 about free Boost for month 1
- [ ] Pick 1 channel (Facebook / Telegram / TikTok)
- [ ] Pick Boost price
- [ ] Send the GitHub repo link so the live link can go up
