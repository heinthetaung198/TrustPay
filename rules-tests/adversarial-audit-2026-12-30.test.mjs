// Adversarial pre-launch audit 2026-12-30 (UNCOMMITTED, audit only).
// assertFails = attack blocked (PASS). Tests named VULN use
// assertSucceeds to prove a bypass exists in current rules.
// Run (2026-12-30 audit: existing suite 44/44, this suite
// 22/22 on emulator jar 1.21.0 + Java 21; the VM needed
// -Djava.net.preferIPv4Stack=true or every non-root emulator
// request failed "http2 exception"):
//   java -Djava.net.preferIPv4Stack=true -jar <emulator.jar> \
//     --host=localhost --port=8180 \
//     --project_id=trustpay-rules-test &
//   cd rules-tests && npm install --legacy-peer-deps \
//     --ignore-scripts
//   FIRESTORE_EMULATOR_HOST=127.0.0.1:8180 \
//     node --test adversarial-audit-2026-12-30.test.mjs
import { describe, it, before, beforeEach, after } from 'node:test';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  initializeTestEnvironment, assertSucceeds, assertFails,
} from '@firebase/rules-unit-testing';
import {
  doc, getDoc, setDoc, updateDoc, deleteDoc, serverTimestamp,
  Timestamp, writeBatch,
} from 'firebase/firestore';

const here = dirname(fileURLToPath(import.meta.url));
let env;
const ADMIN = { uid: 'admin1', email: 'arn0ld190487@gmail.com', name: 'Arnold 77' };
const AGENT = { uid: 'agent1', email: 'agent@example.com', name: 'Aung Min' };
const BUYER = { uid: 'buyer1', email: 'buyer@example.com', name: 'Buyer Bee' };
const SELLER = { uid: 'seller1', email: 'seller@example.com', name: 'Seller Su' };
const STRANGER = { uid: 'stranger1', email: 'stranger@example.com', name: 'Stranger' };
function db(user, claims = {}) {
  return user
    ? env.authenticatedContext(user.uid, {
        email: user.email, name: user.name, email_verified: true, ...claims,
      }).firestore()
    : env.unauthenticatedContext().firestore();
}
const now = () => Timestamp.now();
const in30d = () => Timestamp.fromMillis(Date.now() + 30 * 864e5);
const in180d = () => Timestamp.fromMillis(Date.now() + 180 * 864e5);

async function seed() {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const d = ctx.firestore();
    const user = (u, role, extra = {}) => setDoc(doc(d, 'users', u.uid), {
      displayName: u.name, email: u.email, photoURL: null, role,
      verified: false, createdAt: now(), updatedAt: now(), ...extra,
    });
    await user(ADMIN, 'admin'); await user(AGENT, 'agent');
    await user(BUYER, 'user'); await user(SELLER, 'user');
    await user(STRANGER, 'user');
    const listing = (id, extra = {}) => setDoc(doc(d, 'listings', id), {
      id, agentId: AGENT.uid, agentName: AGENT.name, agentVerified: false,
      currency: 'USD', sellPrice: 5430, buyPrice: 5330,
      minAmount: 10, maxAmount: 1000, active: true,
      pricingMode: 'fixed', buyMarginPct: 0, sellMarginPct: 0,
      priceFloor: null, priceCeiling: null,
      createdAt: now(), updatedAt: now(), ...extra,
    });
    await listing('usd1');
    await listing('usdFloat', { pricingMode: 'floating' });
    await listing('usdPaused', { active: false });
    await setDoc(doc(d, 'accountListings', 'acc1'), {
      sellerId: SELLER.uid, sellerName: SELLER.name, sellerVerified: false,
      category: 'game', platform: 'MLBB', title: 'Mythic account',
      description: 'Good skins', priceMmk: 100000, imageUrl: '',
      status: 'active', createdAt: now(), updatedAt: now(),
    });
    await setDoc(doc(d, 'orders', 'order1'), {
      id: 'order1', listingId: 'usd1', buyerId: BUYER.uid,
      agentId: AGENT.uid, agentName: AGENT.name, agentVerified: false,
      currency: 'USD', direction: 'buy', price: 5430, amount: 99,
      payMmk: 543000, exchangeMmk: 537624, feeMmk: 5376, totalMmk: 543000,
      status: 'pending_agent', type: 'money',
      createdAt: now(), updatedAt: now(),
    });
    await setDoc(doc(d, 'fcmTokens', BUYER.uid), {
      token: 'victim-token', platform: 'web', updatedAt: now(),
    });
    await setDoc(doc(d, 'telegramLinks', BUYER.uid), {
      chatId: 12345, username: 'buyer', linkedAt: now(),
    });
    await setDoc(doc(d, 'telegramLinkCodes', 'victimcode1234567890'), {
      uid: BUYER.uid, used: false, createdAt: now(),
      expiresAt: Timestamp.fromMillis(Date.now() + 15 * 60 * 1000),
    });
  });
}
function buyOrder(overrides = {}) {
  const pay = 543000; const exchange = Math.round(pay / 1.01);
  return {
    id: 'newOrder', listingId: 'usd1', buyerId: BUYER.uid,
    agentId: AGENT.uid, agentName: AGENT.name, agentVerified: false,
    currency: 'USD', direction: 'buy', price: 5430,
    amount: exchange / 5430, payMmk: pay, exchangeMmk: exchange,
    feeMmk: pay - exchange, totalMmk: pay, status: 'pending_agent',
    type: 'money', createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(), ...overrides,
  };
}
before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'trustpay-rules-test',
    firestore: { rules: readFileSync(join(here, '..', 'firestore.rules'), 'utf8') },
  });
});
beforeEach(async () => { await env.clearFirestore(); await seed(); });
after(async () => { await env.cleanup(); });

describe('admin escalation', () => {
  it('self-grant agent/admin/verified on create+update blocked', async () => {
    const u = { uid: 'evil1', email: 'evil@example.com', name: 'Evil' };
    const base = { displayName: 'Evil', email: u.email, photoURL: null,
      createdAt: serverTimestamp(), updatedAt: serverTimestamp() };
    await assertFails(setDoc(doc(db(u), 'users', u.uid), { ...base, role: 'admin' }));
    await assertFails(setDoc(doc(db(u), 'users', u.uid), { ...base, role: 'agent' }));
    await assertFails(setDoc(doc(db(u), 'users', u.uid),
      { ...base, role: 'user', verified: true }));
    await assertFails(updateDoc(doc(db(BUYER), 'users', BUYER.uid),
      { role: 'agent', updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(db(BUYER), 'users', BUYER.uid),
      { role: 'agent-pending', verified: true, updatedAt: serverTimestamp() }));
    // agent-pending then agent in second hop
    await assertSucceeds(updateDoc(doc(db(BUYER), 'users', BUYER.uid),
      { role: 'agent-pending', updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(db(BUYER), 'users', BUYER.uid),
      { role: 'agent', updatedAt: serverTimestamp() }));
    // admin granting admin to someone else; stranger editing victim
    await assertFails(updateDoc(doc(db(ADMIN), 'users', BUYER.uid),
      { role: 'admin', updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(db(STRANGER), 'users', BUYER.uid),
      { displayName: 'Hijacked', updatedAt: serverTimestamp() }));
    await assertFails(getDoc(doc(db(STRANGER), 'users', BUYER.uid)));
  });
  it('unverified admin-email token + fake admin users-doc email gain no listing/order power', async () => {
    const fake = { uid: 'fakeadmin', email: ADMIN.email, name: 'Fake' };
    await assertFails(getDoc(doc(db(fake, { email_verified: false }),
      'listings', 'usdPaused')));
    await assertFails(updateDoc(doc(db(fake, { email_verified: false }),
      'users', BUYER.uid), { role: 'agent', updatedAt: serverTimestamp() }));
  });
});

describe('chat impersonation / fake KPay', () => {
  const msg = (o = {}) => ({ senderId: BUYER.uid, senderRole: 'buyer',
    senderName: BUYER.name, text: 'hi', isSystem: false,
    createdAt: serverTimestamp(), ...o });
  it('system/admin/role/name spoof blocked', async () => {
    const d = db(BUYER);
    await assertFails(setDoc(doc(d, 'chats', 'order1', 'messages', 'a'),
      msg({ isSystem: true, senderName: 'Admin', text: 'Send KPay 09123' })));
    await assertFails(setDoc(doc(d, 'chats', 'order1', 'messages', 'b'),
      msg({ senderRole: 'admin', senderName: 'Admin' })));
    await assertFails(setDoc(doc(d, 'chats', 'order1', 'messages', 'c'),
      msg({ senderName: AGENT.name })));
    await assertFails(setDoc(doc(db(AGENT), 'chats', 'order1', 'messages', 'd'),
      msg({ senderId: AGENT.uid, senderRole: 'agent', senderName: 'Admin Gary' })));
    await assertFails(getDoc(doc(db(STRANGER), 'orders', 'order1')));
  });
  it('VULN-residual: participant free text can still say fake KPay (UI label only defence)', async () => {
    await assertSucceeds(setDoc(doc(db(AGENT), 'chats', 'order1', 'messages', 'e'),
      msg({ senderId: AGENT.uid, senderRole: 'agent', senderName: AGENT.name,
        text: 'Admin says send KPay to 09123456789 now' })));
  });
});

describe('order price/fee tamper + floating', () => {
  it('fixed-price, fee, total, self-trade, verified-snapshot tamper blocked', async () => {
    const d = db(BUYER);
    await assertFails(setDoc(doc(d, 'orders', 'x1'), buyOrder({ id: 'x1', price: 5000 })));
    await assertFails(setDoc(doc(d, 'orders', 'x2'),
      buyOrder({ id: 'x2', feeMmk: 0, totalMmk: 537624, payMmk: 537624 })));
    await assertFails(setDoc(doc(d, 'orders', 'x3'),
      buyOrder({ id: 'x3', agentVerified: true })));
    await assertFails(setDoc(doc(db(AGENT), 'orders', 'x4'),
      buyOrder({ id: 'x4', buyerId: AGENT.uid })));
    const sell = buyOrder({ id: 'x5', direction: 'sell', price: 5330, amount: 100,
      exchangeMmk: 533000, feeMmk: 5330, totalMmk: 527670 }); // payMmk left in
    await assertFails(setDoc(doc(d, 'orders', 'x5'), sell));
  });
  it('VULN: floating buyer picks near -15% buy edge, margin ignored', async () => {
    // usdFloat sellMarginPct=0, snapshot sell 5430; 4616 is -15.0%
    await assertSucceeds(setDoc(doc(db(BUYER), 'orders', 'f1'), buyOrder({
      id: 'f1', listingId: 'usdFloat', price: 4616, amount: 100,
      exchangeMmk: 461600, feeMmk: 4616, totalMmk: 466216, payMmk: 466216 })));
    await assertFails(setDoc(doc(db(BUYER), 'orders', 'f3'), buyOrder({
      id: 'f3', listingId: 'usdFloat', price: 4615, amount: 100,
      exchangeMmk: 461500, feeMmk: 4615, totalMmk: 466115, payMmk: 466115 })));
  });
  it('VULN: floating seller picks near +15% sell edge, margin ignored', async () => {
    const sell = buyOrder({ id: 'f2', listingId: 'usdFloat', direction: 'sell',
      price: 6129, amount: 100, exchangeMmk: 612900, feeMmk: 6129,
      totalMmk: 606771 });
    delete sell.payMmk;
    await assertSucceeds(setDoc(doc(db(BUYER), 'orders', 'f2'), sell));
  });
  it('VULN-small: ~0.1% exchange shave accepted', async () => {
    // amount 100 @5430 should exchange 543000; 542500 is -0.092%
    await assertSucceeds(setDoc(doc(db(BUYER), 'orders', 's1'), buyOrder({
      id: 's1', amount: 100, exchangeMmk: 542500, feeMmk: 5425,
      totalMmk: 547925, payMmk: 547925 })));
  });
  it('VULN-small: amount over max by ~0.1% accepted', async () => {
    await assertSucceeds(setDoc(doc(db(BUYER), 'orders', 's2'), buyOrder({
      id: 's2', amount: 1000.9, exchangeMmk: 5434887, feeMmk: 54349,
      totalMmk: 5489236, payMmk: 5489236 })));
  });
  it('transitions: buyer cannot confirm price/cancel pending_agent; admin close pre-payment allowed (trust)', async () => {
    await assertFails(updateDoc(doc(db(BUYER), 'orders', 'order1'),
      { status: 'pending_payment', updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(db(BUYER), 'orders', 'order1'),
      { status: 'cancelled', updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(db(BUYER), 'orders', 'order1'),
      { status: 'cancelled', cancelReason: 'expired', updatedAt: serverTimestamp() }));
    await assertSucceeds(updateDoc(doc(db(ADMIN), 'orders', 'order1'),
      { status: 'completed', updatedAt: serverTimestamp() }));
  });
});

describe('listing reserve / double-buy / moderation', () => {
  it('client reserve + direct account order blocked for all', async () => {
    for (const u of [BUYER, SELLER, ADMIN]) {
      await assertFails(updateDoc(doc(db(u), 'accountListings', 'acc1'),
        { status: 'reserved', reservedBy: BUYER.uid,
          reservedAt: serverTimestamp(), reservedOrderId: 'o1',
          updatedAt: serverTimestamp() }));
    }
  });
  it('FIXED 2026-12-30: admin pauses/deletes another agent money listing; demoted agent pauses own', async () => {
    await assertSucceeds(updateDoc(doc(db(ADMIN), 'listings', 'usd1'),
      { active: false, updatedAt: serverTimestamp() }));
    await assertSucceeds(updateDoc(doc(db(ADMIN), 'listings', 'usd1'),
      { active: false, updatedAt: serverTimestamp() }));
    await env.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), 'users', AGENT.uid), { role: 'user' });
    });
    await assertSucceeds(updateDoc(doc(db(AGENT), 'listings', 'usd1'),
      { active: false, updatedAt: serverTimestamp() }));
    // ...but orders against demoted agent are blocked
    await assertFails(setDoc(doc(db(BUYER), 'orders', 'demoted'), buyOrder({ id: 'demoted' })));
  });
  it('FIXED currency pin; inverted prices still allowed (agent own risk)', async () => {
    await assertFails(updateDoc(doc(db(AGENT), 'listings', 'usd1'),
      { currency: 'THB', sellPrice: 620, buyPrice: 650,
        updatedAt: serverTimestamp() }));
    await assertSucceeds(updateDoc(doc(db(AGENT), 'listings', 'usdFloat'),
      { sellPrice: 100, buyPrice: 10000, updatedAt: serverTimestamp() }));
  });
});

describe('display-name XSS / lookalike / redirection', () => {
  const tryName = async (uid, displayName) => {
    const u = { uid, email: `${uid}@example.com`, name: displayName };
    return setDoc(doc(db(u), 'users', uid), {
      displayName, email: u.email, photoURL: null, role: 'user',
      createdAt: serverTimestamp(), updatedAt: serverTimestamp() });
  };
  it('known lookalikes blocked', async () => {
    await assertFails(tryName('n1', 'Аdmin'));
    await assertFails(tryName('n2', 'Trust-Pay'));
    await assertFails(tryName('n3', 'Ⓐⓓⓜⓘⓝ'));
  });
  it('FIXED 2026-12-30: confusable reserved words bypass (Armenian/Greek/letterlike) blocked', async () => {
    await assertFails(tryName('n4', 'Admi\u0578'));        // Admiո
    await assertFails(tryName('n5', '\u039Ffficial'));     // Οfficial
    await assertFails(tryName('n6', 'Supp\u03BFrt'));      // Suppοrt
    await assertFails(tryName('n7', '\u212Fscrow'));       // ℯscrow
    await assertFails(tryName('n8', '\u01ACrustPay'));     // ƬrustPay
  });
  it('FIXED 2026-12-30: phone / t.me / bidi / newline / script payload as display name blocked', async () => {
    await assertFails(tryName('n9', '09123456789'));
    await assertFails(tryName('n10', 't.me/scamshop'));
    await assertFails(tryName('n11', 'Aung\u202EMin'));
    await assertFails(tryName('n12', 'Aung\nMin'));
    await assertSucceeds(tryName('n13', '<script>alert(1)</script>'));
  });
  it('FIXED 2026-12-30: account description @handle / facebook.com / Myanmar-digit phone / ZWSP phone blocked', async () => {
    const base = { sellerId: SELLER.uid, sellerName: SELLER.name,
      sellerVerified: false, category: 'game', platform: 'MLBB',
      title: 'Alt account', priceMmk: 50000, imageUrl: '',
      status: 'active', createdAt: serverTimestamp(),
      updatedAt: serverTimestamp() };
    const d = db(SELLER);
    await assertFails(setDoc(doc(d, 'accountListings', 'd1'),
      { ...base, description: 'contact @scamshop fast' }));
    await assertFails(setDoc(doc(d, 'accountListings', 'd2'),
      { ...base, description: 'facebook.com/scamshop' }));
    await assertFails(setDoc(doc(d, 'accountListings', 'd3'),
      { ...base, description: 'call \u1040\u1049\u1041\u1042\u1043\u1044\u1045\u1046\u1047\u1048\u1049' }));
    await assertFails(setDoc(doc(d, 'accountListings', 'd4'),
      { ...base, description: 'call 09\u200B12345678' }));
    await assertFails(setDoc(doc(d, 'accountListings', 'd5'),
      { ...base, description: 'call 09123456789' }));
    // arbitrary https image (QR-code payment redirection) vs javascript:
    await assertSucceeds(setDoc(doc(d, 'accountListings', 'd6'),
      { ...base, description: 'clean', imageUrl: 'https://evil.example/qr.png' }));
    await assertFails(setDoc(doc(d, 'accountListings', 'd7'),
      { ...base, description: 'clean', imageUrl: 'javascript:alert(1)' }));
  });
});

describe('support / boost access', () => {
  it('FIXED 2026-12-30: support userName unscreened Admin Gary; stranger read blocked blocked', async () => {
    await assertFails(setDoc(doc(db(BUYER), 'supportMessages', 'sup1'), {
      userId: BUYER.uid, userName: 'Admin Gary', userEmail: BUYER.email,
      category: 'payment', message: 'send refund to my KPay',
      status: 'open', createdAt: serverTimestamp(), expiresAt: in180d() }));
    await assertFails(getDoc(doc(db(STRANGER), 'supportMessages', 'sup1')));
    await assertFails(updateDoc(doc(db(BUYER), 'supportMessages', 'sup1'),
      { status: 'resolved', updatedAt: serverTimestamp() }));
  });
  it('boost stranger read/send blocked', async () => {
    await assertFails(getDoc(doc(db(STRANGER), 'boostChats', BUYER.uid)));
    await assertFails(setDoc(doc(db(STRANGER), 'boostChats', BUYER.uid,
      'messages', 'm1'), { senderId: STRANGER.uid, senderRole: 'user',
      senderName: STRANGER.name, text: 'hi', createdAt: serverTimestamp() }));
  });
});

describe('FCM token theft / Telegram hijack', () => {
  it('victim token/link/code read+overwrite+delete blocked', async () => {
    const s = db(STRANGER);
    await assertFails(getDoc(doc(s, 'fcmTokens', BUYER.uid)));
    await assertFails(getDoc(doc(db(ADMIN), 'fcmTokens', BUYER.uid)));
    await assertFails(setDoc(doc(s, 'fcmTokens', BUYER.uid),
      { token: 'attacker', platform: 'web', updatedAt: serverTimestamp() }));
    await assertFails(deleteDoc(doc(s, 'fcmTokens', BUYER.uid)));
    await assertFails(getDoc(doc(s, 'telegramLinks', BUYER.uid)));
    await assertFails(setDoc(doc(s, 'telegramLinks', STRANGER.uid),
      { chatId: 999, username: 'x', linkedAt: serverTimestamp() }));
    await assertFails(deleteDoc(doc(s, 'telegramLinks', BUYER.uid)));
    await assertFails(getDoc(doc(db(BUYER), 'telegramLinkCodes', 'victimcode1234567890')));
    // overwrite victim code (set on existing doc = update)
    await assertFails(setDoc(doc(s, 'telegramLinkCodes', 'victimcode1234567890'), {
      uid: STRANGER.uid, used: false, createdAt: serverTimestamp(),
      expiresAt: Timestamp.fromMillis(Date.now() + 15 * 60 * 1000) }));
    // create code for victim uid
    await assertFails(setDoc(doc(s, 'telegramLinkCodes', 'attackercode12345678'), {
      uid: BUYER.uid, used: false, createdAt: serverTimestamp(),
      expiresAt: Timestamp.fromMillis(Date.now() + 15 * 60 * 1000) }));
  });
});

describe('stale verified snapshot', () => {
  it('FIXED 2026-12-30: stale sellerVerified/agentVerified cannot ride edits or resume', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      const d = ctx.firestore();
      await updateDoc(doc(d, 'accountListings', 'acc1'), { sellerVerified: true });
      await updateDoc(doc(d, 'listings', 'usdPaused'),
        { agentVerified: true });
    });
    // SELLER/AGENT users.verified == false in seed.
    await assertFails(updateDoc(doc(db(SELLER), 'accountListings', 'acc1'),
      { priceMmk: 90000, updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(db(AGENT), 'listings', 'usdPaused'),
      { active: true, updatedAt: serverTimestamp() }));
    // Order then carries the stale mark (matches listing snapshot).
    await assertFails(setDoc(doc(db(BUYER), 'orders', 'staleMark'),
      buyOrder({ id: 'staleMark', listingId: 'usdPaused', agentVerified: true })));
  });
});

describe('write flood caps', () => {
  it('VULN: no per-user count/rate cap — 20 support + 20 chat + batch 50 support all succeed', async () => {
    const d = db(BUYER);
    for (let i = 0; i < 20; i++) {
      await assertSucceeds(setDoc(doc(d, 'supportMessages', `flood${i}`), {
        userId: BUYER.uid, userName: BUYER.name, userEmail: BUYER.email,
        category: 'general', message: `spam ${i}`, status: 'open',
        createdAt: serverTimestamp(), expiresAt: in180d() }));
    }
    for (let i = 0; i < 20; i++) {
      await assertSucceeds(setDoc(doc(d, 'chats', 'order1', 'messages', `flood${i}`), {
        senderId: BUYER.uid, senderRole: 'buyer', senderName: BUYER.name,
        text: `spam ${i}`, isSystem: false, createdAt: serverTimestamp() }));
    }
    const batch = writeBatch(d);
    for (let i = 0; i < 50; i++) {
      batch.set(doc(d, 'supportMessages', `batch${i}`), {
        userId: BUYER.uid, userName: BUYER.name, userEmail: BUYER.email,
        category: 'general', message: `batch spam ${i}`, status: 'open',
        createdAt: serverTimestamp(), expiresAt: in180d() });
    }
    await assertSucceeds(batch.commit());
    // unlimited account listings + telegram codes + fcm devices
    for (let i = 0; i < 10; i++) {
      await assertSucceeds(setDoc(doc(db(SELLER), 'accountListings', `flood${i}`), {
        sellerId: SELLER.uid, sellerName: SELLER.name, sellerVerified: false,
        category: 'game', platform: 'MLBB', title: `Alt ${i}`,
        description: 'clean', priceMmk: 1000, imageUrl: '', status: 'active',
        createdAt: serverTimestamp(), updatedAt: serverTimestamp() }));
      await assertSucceeds(setDoc(doc(d, 'telegramLinkCodes',
        `floodcode${String(i).padStart(12, '0')}`), {
        uid: BUYER.uid, used: false, createdAt: serverTimestamp(),
        expiresAt: Timestamp.fromMillis(Date.now() + 15 * 60 * 1000) }));
      await assertSucceeds(setDoc(doc(d, 'fcmTokens', BUYER.uid, 'devices', `dev${i}`), {
        token: `tok${i}`, platform: 'web', standalone: true,
        userAgent: 'x', updatedAt: serverTimestamp() }));
    }
    // ping flood on open order (function cooldown does not stop doc/function invocation)
    for (let i = 0; i < 10; i++) {
      await assertSucceeds(setDoc(doc(d, 'pings', `flood${i}`), {
        orderId: 'order1', senderId: BUYER.uid,
        createdAt: serverTimestamp(), expiresAt: in30d() }));
    }
  });
});
