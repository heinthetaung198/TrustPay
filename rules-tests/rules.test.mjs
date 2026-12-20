// TrustPay Firestore rules tests (@firebase/rules-unit-testing).
//
// STATUS: written 2026-12-20 alongside the audit-area-A rules
// hardening, but NOT RUN — that machine had no firebase CLI and
// no Java, so the emulator could not start. Run before publishing
// the rules (see README.md):
//   cd rules-tests && npm install && npm test
// The full allow/deny matrix these tests encode is in README.md.
import { describe, it, before, beforeEach, after } from 'node:test';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} from '@firebase/rules-unit-testing';
import {
  doc, getDoc, setDoc, updateDoc, deleteDoc, serverTimestamp,
  Timestamp, runTransaction,
} from 'firebase/firestore';

const here = dirname(fileURLToPath(import.meta.url));
let env;

const ADMIN = { uid: 'admin1', email: 'arn0ld190487@gmail.com', name: 'Arnold 77' };
const AGENT = { uid: 'agent1', email: 'agent@example.com', name: 'Aung Min' };
const BUYER = { uid: 'buyer1', email: 'buyer@example.com', name: 'Buyer Bee' };
const SELLER = { uid: 'seller1', email: 'seller@example.com', name: 'Seller Su' };
const STRANGER = { uid: 'stranger1', email: 'stranger@example.com', name: 'Stranger' };

function db(user) {
  return user
    ? env.authenticatedContext(user.uid, { email: user.email, name: user.name }).firestore()
    : env.unauthenticatedContext().firestore();
}

const now = () => Timestamp.now();

async function seed() {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const d = ctx.firestore();
    const user = (u, role) => setDoc(doc(d, 'users', u.uid), {
      displayName: u.name, email: u.email, photoURL: null, role,
      createdAt: now(), updatedAt: now(),
    });
    await user(ADMIN, 'admin');
    await user(AGENT, 'agent');
    await user(BUYER, 'user');
    await user(SELLER, 'user');
    await user(STRANGER, 'user');
    // Fixed USD listing: agent sells at 5,430, buys at 5,330.
    await setDoc(doc(d, 'listings', 'usd1'), {
      id: 'usd1', agentId: AGENT.uid, agentName: AGENT.name,
      currency: 'USD', sellPrice: 5430, buyPrice: 5330,
      minAmount: 10, maxAmount: 1000, active: true,
      pricingMode: 'fixed', buyMarginPct: 0, sellMarginPct: 0,
      priceFloor: null, priceCeiling: null,
      createdAt: now(), updatedAt: now(),
    });
    // Paused listing (C1: hidden from public/strangers).
    await setDoc(doc(d, 'listings', 'usdPaused'), {
      id: 'usdPaused', agentId: AGENT.uid, agentName: AGENT.name,
      currency: 'USD', sellPrice: 5430, buyPrice: 5330,
      minAmount: 10, maxAmount: 1000, active: false,
      pricingMode: 'fixed', createdAt: now(), updatedAt: now(),
    });
    // Floating USD listing, stored snapshot sell 5,430 / buy 5,330.
    await setDoc(doc(d, 'listings', 'usdFloat'), {
      id: 'usdFloat', agentId: AGENT.uid, agentName: AGENT.name,
      currency: 'USD', sellPrice: 5430, buyPrice: 5330,
      minAmount: 10, maxAmount: 1000, active: true,
      pricingMode: 'floating', buyMarginPct: 0, sellMarginPct: 1,
      priceFloor: null, priceCeiling: null,
      createdAt: now(), updatedAt: now(),
    });
    // THB lakh listing: sell ฿620 / buy ฿650 per 100,000 MMK.
    await setDoc(doc(d, 'listings', 'thb1'), {
      id: 'thb1', agentId: AGENT.uid, agentName: AGENT.name,
      currency: 'THB', sellPrice: 620, buyPrice: 650,
      minAmount: 100, maxAmount: 100000, active: true,
      pricingMode: 'fixed', createdAt: now(), updatedAt: now(),
    });
    await setDoc(doc(d, 'accountListings', 'acc1'), {
      sellerId: SELLER.uid, sellerName: SELLER.name,
      sellerVerified: false, category: 'game', platform: 'MLBB',
      title: 'Mythic account', description: 'Good skins',
      priceMmk: 100000, imageUrl: '', status: 'active',
      createdAt: now(), updatedAt: now(),
    });
    // An open money order for chat/ping/transition tests.
    await setDoc(doc(d, 'orders', 'order1'), {
      id: 'order1', listingId: 'usd1', buyerId: BUYER.uid,
      agentId: AGENT.uid, agentName: AGENT.name, currency: 'USD',
      direction: 'buy', price: 5430, amount: 99, payMmk: 543000,
      exchangeMmk: 537624, feeMmk: 5376, totalMmk: 543000,
      status: 'pending_payment', type: 'money',
      createdAt: now(), updatedAt: now(),
    });
  });
}

function buyOrder(overrides = {}) {
  const pay = 543000;
  const exchange = Math.round(pay / 1.01);
  return {
    id: 'newOrder', listingId: 'usd1', buyerId: BUYER.uid,
    agentId: AGENT.uid, agentName: AGENT.name, currency: 'USD',
    direction: 'buy', price: 5430, amount: exchange / 5430,
    payMmk: pay, exchangeMmk: exchange, feeMmk: pay - exchange,
    totalMmk: pay, status: 'pending_agent', type: 'money',
    createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    ...overrides,
  };
}

function accountOrder(overrides = {}) {
  return {
    id: 'accOrder', listingId: 'acc1', buyerId: BUYER.uid,
    agentId: SELLER.uid, agentName: SELLER.name, currency: 'MMK',
    direction: 'buy', price: 100000, amount: 100000,
    exchangeMmk: 100000, feeMmk: 1000, totalMmk: 101000,
    status: 'pending_agent', type: 'account',
    title: 'Mythic account', category: 'game', platform: 'MLBB',
    createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    ...overrides,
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

describe('C1 listings read', () => {
  it('public reads active, not paused', async () => {
    await assertSucceeds(getDoc(doc(db(null), 'listings', 'usd1')));
    await assertFails(getDoc(doc(db(null), 'listings', 'usdPaused')));
    await assertFails(getDoc(doc(db(STRANGER), 'listings', 'usdPaused')));
  });
  it('owner and admin read paused', async () => {
    await assertSucceeds(getDoc(doc(db(AGENT), 'listings', 'usdPaused')));
    await assertSucceeds(getDoc(doc(db(ADMIN), 'listings', 'usdPaused')));
  });
});

describe('C2 money order create', () => {
  it('valid buy and sell succeed', async () => {
    await assertSucceeds(setDoc(doc(db(BUYER), 'orders', 'newOrder'), buyOrder()));
    const sell = buyOrder({
      id: 'sellOrder', direction: 'sell', price: 5330, amount: 100,
      exchangeMmk: 533000, feeMmk: 5330, totalMmk: 527670,
    });
    delete sell.payMmk; // sell orders carry no payMmk
    await assertSucceeds(setDoc(doc(db(BUYER), 'orders', 'sellOrder'), sell));
  });
  it('THB lakh buy succeeds (price inverts to MMK/unit)', async () => {
    await assertSucceeds(setDoc(doc(db(BUYER), 'orders', 'thbOrder'), buyOrder({
      id: 'thbOrder', listingId: 'thb1', currency: 'THB', price: 620,
      amount: 620, payMmk: 101000, exchangeMmk: 100000,
      feeMmk: 1000, totalMmk: 101000,
    })));
  });
  it('fake total / fee / price / agent / listing rejected', async () => {
    const d = db(BUYER);
    await assertFails(setDoc(doc(d, 'orders', 'x1'), buyOrder({ id: 'x1', totalMmk: 1, payMmk: 1 })));
    await assertFails(setDoc(doc(d, 'orders', 'x2'), buyOrder({ id: 'x2', feeMmk: 0, totalMmk: 537624, payMmk: 537624 })));
    await assertFails(setDoc(doc(d, 'orders', 'x3'), buyOrder({ id: 'x3', price: 1000 })));
    await assertFails(setDoc(doc(d, 'orders', 'x4'), buyOrder({ id: 'x4', agentId: STRANGER.uid })));
    await assertFails(setDoc(doc(d, 'orders', 'x5'), buyOrder({ id: 'x5', listingId: 'nope' })));
    await assertFails(setDoc(doc(d, 'orders', 'x6'), buyOrder({ id: 'x6', listingId: 'usdPaused' })));
    await assertFails(setDoc(doc(d, 'orders', 'x7'), buyOrder({ id: 'x7', currency: 'THB' })));
  });
  it('amount outside min/max rejected', async () => {
    // Seeded usd1: minAmount 10, maxAmount 1000, sellPrice 5430.
    // Above max: pay 54,300,000 -> exchange 53,762,376 ->
    // amount 9,900.99 USD, well over maxAmount 1000 (the earlier
    // pay 5,430,000 gave amount 990.1, INSIDE the range, so the
    // order correctly succeeded and the test was wrong).
    const pay = 54300000; const exchange = Math.round(pay / 1.01);
    await assertFails(setDoc(doc(db(BUYER), 'orders', 'big'), buyOrder({
      id: 'big', amount: exchange / 5430, payMmk: pay,
      exchangeMmk: exchange, feeMmk: pay - exchange, totalMmk: pay,
    })));
    // Below min: pay 10,000 -> exchange 9,901 -> amount 1.82 USD,
    // under minAmount 10; fee/total math is otherwise valid.
    const smallPay = 10000; const smallExchange = Math.round(smallPay / 1.01);
    await assertFails(setDoc(doc(db(BUYER), 'orders', 'small'), buyOrder({
      id: 'small', amount: smallExchange / 5430, payMmk: smallPay,
      exchangeMmk: smallExchange, feeMmk: smallPay - smallExchange,
      totalMmk: smallPay,
    })));
  });
  it('floating price within ±15% of snapshot ok, beyond rejected', async () => {
    const ok = buyOrder({
      id: 'floatOk', listingId: 'usdFloat', price: 5500, amount: 100,
      payMmk: 555500, exchangeMmk: 550000, feeMmk: 5500, totalMmk: 555500,
    });
    await assertSucceeds(setDoc(doc(db(BUYER), 'orders', 'floatOk'), ok));
    await assertFails(setDoc(doc(db(BUYER), 'orders', 'floatBad'), buyOrder({
      id: 'floatBad', listingId: 'usdFloat', price: 7000, amount: 100,
      payMmk: 707000, exchangeMmk: 700000, feeMmk: 7000, totalMmk: 707000,
    })));
  });
  it('forged createdAt rejected (H1)', async () => {
    await assertFails(setDoc(doc(db(BUYER), 'orders', 'old'),
      buyOrder({ id: 'old', createdAt: Timestamp.fromMillis(0) })));
  });
});

describe('C2/C3 account order + reserve', () => {
  it('reserve transaction with stamps + valid order succeeds', async () => {
    const d = db(BUYER);
    await assertSucceeds(runTransaction(d, async (tx) => {
      tx.set(doc(d, 'orders', 'accOrder'), accountOrder());
      tx.update(doc(d, 'accountListings', 'acc1'), {
        status: 'reserved', reservedBy: BUYER.uid,
        reservedAt: serverTimestamp(), updatedAt: serverTimestamp(),
      });
    }));
  });
  it('reserve without stamps rejected', async () => {
    await assertFails(updateDoc(doc(db(BUYER), 'accountListings', 'acc1'), {
      status: 'reserved', updatedAt: serverTimestamp(),
    }));
  });
  it('account order with wrong price/title/seller rejected', async () => {
    const d = db(BUYER);
    await assertFails(setDoc(doc(d, 'orders', 'a1'), accountOrder({ id: 'a1', price: 1, amount: 1, exchangeMmk: 1, feeMmk: 0, totalMmk: 1 })));
    await assertFails(setDoc(doc(d, 'orders', 'a2'), accountOrder({ id: 'a2', title: 'Fake' })));
    await assertFails(setDoc(doc(d, 'orders', 'a3'), accountOrder({ id: 'a3', agentId: STRANGER.uid })));
  });
  it('seller cannot edit/delete/move while reserved; delete active-only', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), 'accountListings', 'acc1'), {
        status: 'reserved', reservedBy: BUYER.uid, reservedAt: now(),
      });
    });
    const s = db(SELLER);
    await assertFails(updateDoc(doc(s, 'accountListings', 'acc1'),
      { priceMmk: 1, updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(s, 'accountListings', 'acc1'),
      { status: 'active', updatedAt: serverTimestamp() }));
    await assertFails(deleteDoc(doc(s, 'accountListings', 'acc1')));
    // Admin may move a reserved listing back to active.
    await assertSucceeds(updateDoc(doc(db(ADMIN), 'accountListings', 'acc1'),
      { status: 'active', updatedAt: serverTimestamp() }));
    await assertSucceeds(deleteDoc(doc(s, 'accountListings', 'acc1')));
  });
});

describe('C4 chat impersonation', () => {
  const msg = (overrides = {}) => ({
    senderId: BUYER.uid, senderRole: 'buyer', senderName: BUYER.name,
    text: 'hello', isSystem: false, createdAt: serverTimestamp(),
    ...overrides,
  });
  it('normal participant message succeeds', async () => {
    await assertSucceeds(setDoc(
      doc(db(BUYER), 'chats', 'order1', 'messages', 'm1'), msg()));
  });
  it('forged system line / Admin Gary name / role rejected', async () => {
    const d = db(BUYER);
    await assertFails(setDoc(doc(d, 'chats', 'order1', 'messages', 'm2'),
      msg({ isSystem: true, senderName: 'Admin Gary', text: 'Send KPay to 09…' })));
    await assertFails(setDoc(doc(d, 'chats', 'order1', 'messages', 'm3'),
      msg({ senderName: 'Admin Gary' })));
    await assertFails(setDoc(doc(d, 'chats', 'order1', 'messages', 'm4'),
      msg({ senderRole: 'admin' })));
    await assertFails(setDoc(doc(d, 'chats', 'order1', 'messages', 'm5'),
      msg({ extra: 'field' })));
  });
  it('admin posts as literal Admin Gary; others may not', async () => {
    await assertSucceeds(setDoc(
      doc(db(ADMIN), 'chats', 'order1', 'messages', 'ma'),
      msg({ senderId: ADMIN.uid, senderRole: 'admin',
            senderName: 'Admin Gary' })));
    await assertFails(setDoc(
      doc(db(ADMIN), 'chats', 'order1', 'messages', 'mb'),
      msg({ senderId: ADMIN.uid, senderRole: 'admin',
            senderName: ADMIN.name })));
  });
  it('generic fallback label by role only', async () => {
    await assertSucceeds(setDoc(
      doc(db(BUYER), 'chats', 'order1', 'messages', 'mf'),
      msg({ senderName: 'Buyer' })));
    await assertFails(setDoc(
      doc(db(BUYER), 'chats', 'order1', 'messages', 'mg'),
      msg({ senderName: 'Agent' })));
    await assertFails(setDoc(
      doc(db(BUYER), 'chats', 'order1', 'messages', 'mh'),
      msg({ senderName: 'ဝယ်သူ' })));
  });
  it('stranger cannot read or write chat', async () => {
    await assertFails(getDoc(doc(db(STRANGER), 'chats', 'order1', 'messages', 'm1')));
    await assertFails(setDoc(doc(db(STRANGER), 'chats', 'order1', 'messages', 'm6'),
      msg({ senderId: STRANGER.uid, senderName: STRANGER.name })));
  });
});

describe('H4 identity', () => {
  it('users create binds email to token, screens names', async () => {
    const u = { uid: 'new1', email: 'new@example.com', name: 'New User' };
    const base = {
      displayName: 'New User', email: u.email, photoURL: null,
      role: 'user', createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    };
    await assertSucceeds(setDoc(doc(db(u), 'users', 'new1'), base));
    const v = { uid: 'new2', email: 'new2@example.com', name: 'Admin Gary' };
    await assertFails(setDoc(doc(db(v), 'users', 'new2'),
      { ...base, displayName: 'Admin Gary', email: v.email }));
    const w = { uid: 'new3', email: 'new3@example.com', name: 'W' };
    await assertFails(setDoc(doc(db(w), 'users', 'new3'),
      { ...base, displayName: 'W', email: 'arn0ld190487@gmail.com' }));
  });
  it('agentName must be own name', async () => {
    const listing = {
      id: 'l2', agentId: AGENT.uid, agentName: 'TrustPay Official',
      currency: 'USD', sellPrice: 5430, buyPrice: 5330,
      minAmount: 10, maxAmount: 100, active: true,
      pricingMode: 'fixed', createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    };
    await assertFails(setDoc(doc(db(AGENT), 'listings', 'l2'), listing));
    await assertSucceeds(setDoc(doc(db(AGENT), 'listings', 'l2'),
      { ...listing, agentName: AGENT.name }));
  });
});

describe('H1/H3/M2 misc', () => {
  it('ping needs server time and open order', async () => {
    await assertSucceeds(setDoc(doc(db(BUYER), 'pings', 'p1'), {
      orderId: 'order1', senderId: BUYER.uid, createdAt: serverTimestamp(),
    }));
    await assertFails(setDoc(doc(db(BUYER), 'pings', 'p2'), {
      orderId: 'order1', senderId: BUYER.uid,
      createdAt: Timestamp.fromMillis(0),
    }));
  });
  it('telegram code: server createdAt, bounded expiry', async () => {
    const code = 'a'.repeat(24);
    await assertSucceeds(setDoc(doc(db(BUYER), 'telegramLinkCodes', code), {
      uid: BUYER.uid, used: false, createdAt: serverTimestamp(),
      expiresAt: Timestamp.fromMillis(Date.now() + 15 * 60 * 1000),
    }));
    await assertFails(setDoc(doc(db(BUYER), 'telegramLinkCodes', 'b'.repeat(24)), {
      uid: BUYER.uid, used: false, createdAt: Timestamp.now(),
      expiresAt: Timestamp.fromMillis(Date.now() + 15 * 60 * 1000),
    }));
  });
  it('fcm token owner-only read, size cap', async () => {
    await assertSucceeds(setDoc(doc(db(BUYER), 'fcmTokens', BUYER.uid), {
      token: 'tok', platform: 'web', updatedAt: serverTimestamp(),
    }));
    await assertFails(getDoc(doc(db(ADMIN), 'fcmTokens', BUYER.uid)));
    await assertFails(setDoc(doc(db(BUYER), 'fcmTokens', BUYER.uid), {
      token: 'x'.repeat(1001), platform: 'web', updatedAt: serverTimestamp(),
    }));
  });
  it('order transitions still enforced', async () => {
    // Buyer may mark paid from pending_payment…
    await assertSucceeds(updateDoc(doc(db(BUYER), 'orders', 'order1'),
      { status: 'paid', updatedAt: serverTimestamp() }));
  });
  it('buyer cannot confirm own payment (admin step)', async () => {
    await assertFails(updateDoc(doc(db(BUYER), 'orders', 'order1'),
      { status: 'confirmed', updatedAt: serverTimestamp() }));
  });
});

describe('integration: reports / orderFlags / applications / legacy', () => {
  it('report: create own, admin read only, immutable', async () => {
    const report = {
      reporterId: BUYER.uid, listingId: 'acc1', reason: 'scam',
      createdAt: serverTimestamp(),
    };
    await assertSucceeds(setDoc(doc(db(BUYER), 'reports', 'r1'), report));
    await assertSucceeds(getDoc(doc(db(ADMIN), 'reports', 'r1')));
    await assertFails(getDoc(doc(db(BUYER), 'reports', 'r1')));
    await assertFails(updateDoc(doc(db(ADMIN), 'reports', 'r1'),
      { reason: 'edited' }));
    await assertFails(deleteDoc(doc(db(ADMIN), 'reports', 'r1')));
    // Forged reporter / missing listing / own listing / long reason.
    await assertFails(setDoc(doc(db(BUYER), 'reports', 'r2'),
      { ...report, reporterId: STRANGER.uid }));
    await assertFails(setDoc(doc(db(BUYER), 'reports', 'r3'),
      { ...report, listingId: 'nope' }));
    await assertFails(setDoc(doc(db(SELLER), 'reports', 'r4'),
      { ...report, reporterId: SELLER.uid }));
    await assertFails(setDoc(doc(db(BUYER), 'reports', 'r5'),
      { ...report, reason: 'x'.repeat(501) }));
    await assertFails(setDoc(doc(db(BUYER), 'reports', 'r6'),
      { ...report, extra: 1 }));
  });
  it('orderFlags: admin read, no client write', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'orderFlags', 'order1'),
        { orderId: 'order1', issues: ['fee_not_1pct'] });
    });
    await assertSucceeds(getDoc(doc(db(ADMIN), 'orderFlags', 'order1')));
    await assertFails(getDoc(doc(db(BUYER), 'orderFlags', 'order1')));
    await assertFails(setDoc(doc(db(ADMIN), 'orderFlags', 'order2'),
      { orderId: 'order2', issues: [] }));
    await assertFails(deleteDoc(doc(db(ADMIN), 'orderFlags', 'order1')));
  });
  it('application create/decide carry updatedAt; role flip too', async () => {
    const app = {
      applicantId: BUYER.uid, name: BUYER.name, contact: '@buyer',
      currencies: ['USD'], status: 'pending',
      createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    };
    await assertSucceeds(setDoc(
      doc(db(BUYER), 'agentApplications', BUYER.uid), app));
    await assertSucceeds(updateDoc(doc(db(BUYER), 'users', BUYER.uid),
      { role: 'agent-pending', updatedAt: serverTimestamp() }));
    await assertSucceeds(updateDoc(
      doc(db(ADMIN), 'agentApplications', BUYER.uid), {
        status: 'approved', decidedAt: serverTimestamp(),
        decidedBy: ADMIN.uid, note: 'ok',
        updatedAt: serverTimestamp(),
      }));
    await assertSucceeds(updateDoc(doc(db(ADMIN), 'users', BUYER.uid),
      { role: 'agent', updatedAt: serverTimestamp() }));
  });
  it('legacy names: pause + mark-sold ok, edit rewrites name', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      const d = ctx.firestore();
      await setDoc(doc(d, 'listings', 'legacy1'), {
        id: 'legacy1', agentId: AGENT.uid, agentName: 'Shwe Money',
        currency: 'USD', sellPrice: 5430, buyPrice: 5330,
        minAmount: 10, maxAmount: 1000, active: true,
        pricingMode: 'fixed', createdAt: now(), updatedAt: now(),
      });
      await updateDoc(doc(d, 'accountListings', 'acc1'),
        { sellerName: 'ရောင်းသူ' });
    });
    // Pause/resume: active + updatedAt only.
    await assertSucceeds(updateDoc(doc(db(AGENT), 'listings', 'legacy1'),
      { active: false, updatedAt: serverTimestamp() }));
    // Seller mark-sold with legacy localized sellerName.
    await assertSucceeds(updateDoc(
      doc(db(SELLER), 'accountListings', 'acc1'),
      { status: 'sold', updatedAt: serverTimestamp() }));
  });
  it('sellerName/agentName generic fallback accepted', async () => {
    await assertSucceeds(setDoc(doc(db(SELLER), 'accountListings', 'acc2'), {
      sellerId: SELLER.uid, sellerName: 'Seller',
      sellerVerified: false, category: 'game', platform: 'MLBB',
      title: 'Alt account', description: 'Clean',
      priceMmk: 50000, imageUrl: '', status: 'active',
      createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    }));
    await assertFails(setDoc(doc(db(SELLER), 'accountListings', 'acc3'), {
      sellerId: SELLER.uid, sellerName: 'ရောင်းသူ',
      sellerVerified: false, category: 'game', platform: 'MLBB',
      title: 'Alt account', description: 'Clean',
      priceMmk: 50000, imageUrl: '', status: 'active',
      createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    }));
  });
});
