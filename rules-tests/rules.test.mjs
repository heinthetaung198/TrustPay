// TrustPay Firestore rules tests (@firebase/rules-unit-testing).
//
// STATUS: written 2026-12-20 alongside the audit-area-A rules
// hardening; the 29-test version passed on the emulator. This
// re-audit-residual version (dispute freeze, function-only
// reserve, email_verified gate, stamp guard, TTL bounds,
// report/orderFlag admin resolution) is NOT YET RUN — no
// firebase CLI / Java on the editing VM. Run before publishing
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
  Timestamp, runTransaction, writeBatch,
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
const in30d = () => Timestamp.fromMillis(Date.now() + 30 * 24 * 60 * 60 * 1000);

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

describe('re-audit C3: account reserve is function-only', () => {
  it('direct account-order create denied, even perfectly formed', async () => {
    await assertFails(setDoc(doc(db(BUYER), 'orders', 'accOrder'), accountOrder()));
  });
  it('bare reserve denied for buyer, seller and admin', async () => {
    for (const u of [BUYER, SELLER, ADMIN]) {
      await assertFails(updateDoc(doc(db(u), 'accountListings', 'acc1'), {
        status: 'reserved', reservedBy: BUYER.uid,
        reservedAt: serverTimestamp(), reservedOrderId: 'accOrder',
        updatedAt: serverTimestamp(),
      }));
    }
    // The old client transaction (order + reserve together) too.
    const d = db(BUYER);
    await assertFails(runTransaction(d, async (tx) => {
      tx.set(doc(d, 'orders', 'accOrder'), accountOrder());
      tx.update(doc(d, 'accountListings', 'acc1'), {
        status: 'reserved', reservedBy: BUYER.uid,
        reservedAt: serverTimestamp(), updatedAt: serverTimestamp(),
      });
    }));
  });
  it('listing create carrying reserve stamps denied', async () => {
    const base = {
      sellerId: SELLER.uid, sellerName: SELLER.name,
      sellerVerified: false, category: 'game', platform: 'MLBB',
      title: 'Alt', description: 'Clean', priceMmk: 50000,
      imageUrl: '', status: 'active',
      createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    };
    await assertFails(setDoc(doc(db(SELLER), 'accountListings', 'accStamp'),
      { ...base, reservedOrderId: 'ordX' }));
    await assertFails(setDoc(doc(db(SELLER), 'accountListings', 'accStamp2'),
      { ...base, reservedBy: BUYER.uid }));
  });
  it('seller cannot forge reserve stamps; clearing while sold ok', async () => {
    const sDb = db(SELLER);
    // Fake stamp on an active listing (old status-clause hole).
    await assertFails(updateDoc(doc(sDb, 'accountListings', 'acc1'), {
      status: 'sold', reservedBy: 'victim',
      reservedAt: Timestamp.fromMillis(0),
      updatedAt: serverTimestamp(),
    }));
    await assertFails(updateDoc(doc(sDb, 'accountListings', 'acc1'), {
      status: 'active', reservedOrderId: 'fakeOrder',
      updatedAt: serverTimestamp(),
    }));
    // Sold listing with leftover stamps: seller may clear them.
    const { deleteField } = await import('firebase/firestore');
    await env.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), 'accountListings', 'acc1'), {
        status: 'sold', reservedBy: BUYER.uid,
        reservedAt: now(), reservedOrderId: 'accOrder',
      });
    });
    await assertSucceeds(updateDoc(doc(sDb, 'accountListings', 'acc1'), {
      status: 'active', reservedBy: deleteField(),
      reservedAt: deleteField(), reservedOrderId: deleteField(),
      updatedAt: serverTimestamp(),
    }));
  });
  it('seller locked while reserved; admin manual release incl. legacy', async () => {
    const { deleteField } = await import('firebase/firestore');
    // Legacy reservation: reservedBy only, NO reservedOrderId.
    await env.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), 'accountListings', 'acc1'), {
        status: 'reserved', reservedBy: BUYER.uid, reservedAt: now(),
      });
    });
    const sDb = db(SELLER);
    await assertFails(updateDoc(doc(sDb, 'accountListings', 'acc1'),
      { priceMmk: 1, updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(sDb, 'accountListings', 'acc1'),
      { status: 'active', updatedAt: serverTimestamp() }));
    await assertFails(deleteDoc(doc(sDb, 'accountListings', 'acc1')));
    // Admin cannot forge a stamp while releasing…
    await assertFails(updateDoc(doc(db(ADMIN), 'accountListings', 'acc1'), {
      status: 'active', reservedOrderId: 'forged',
      updatedAt: serverTimestamp(),
    }));
    // …but can release the legacy reservation, clearing stamps.
    await assertSucceeds(updateDoc(doc(db(ADMIN), 'accountListings', 'acc1'), {
      status: 'active', reservedBy: deleteField(),
      reservedAt: deleteField(), reservedOrderId: deleteField(),
      updatedAt: serverTimestamp(),
    }));
    await assertSucceeds(deleteDoc(doc(sDb, 'accountListings', 'acc1')));
  });
});

describe('re-audit: dispute freeze + admin resolution', () => {
  async function seedOrder(id, status) {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'orders', id), {
        id, listingId: 'usd1', buyerId: BUYER.uid, agentId: AGENT.uid,
        agentName: AGENT.name, currency: 'USD', direction: 'buy',
        price: 5430, amount: 99, payMmk: 543000, exchangeMmk: 537624,
        feeMmk: 5376, totalMmk: 543000, status, type: 'money',
        createdAt: now(), updatedAt: now(),
      });
    });
  }
  it('dispute denied pre-payment for buyer, agent and admin', async () => {
    for (const [id, status] of [['d1', 'pending_agent'], ['d2', 'pending_payment']]) {
      await seedOrder(id, status);
      for (const u of [BUYER, AGENT, ADMIN]) {
        await assertFails(updateDoc(doc(db(u), 'orders', id),
          { status: 'disputed', updatedAt: serverTimestamp() }));
      }
    }
  });
  it('dispute allowed once paid; admin resolves all three ways', async () => {
    await seedOrder('d3', 'paid');
    await assertSucceeds(updateDoc(doc(db(BUYER), 'orders', 'd3'),
      { status: 'disputed', updatedAt: serverTimestamp() }));
    await assertSucceeds(updateDoc(doc(db(ADMIN), 'orders', 'd3'),
      { status: 'refunded', updatedAt: serverTimestamp() }));
    await seedOrder('d4', 'agent_sent');
    await assertSucceeds(updateDoc(doc(db(AGENT), 'orders', 'd4'),
      { status: 'disputed', updatedAt: serverTimestamp() }));
    await assertSucceeds(updateDoc(doc(db(ADMIN), 'orders', 'd4'),
      { status: 'cancelled', updatedAt: serverTimestamp() }));
    await seedOrder('d5', 'confirmed');
    await assertSucceeds(updateDoc(doc(db(ADMIN), 'orders', 'd5'),
      { status: 'disputed', updatedAt: serverTimestamp() }));
    // Generic admin Close to completed = explicit sold choice.
    await assertSucceeds(updateDoc(doc(db(ADMIN), 'orders', 'd5'),
      { status: 'completed', updatedAt: serverTimestamp() }));
    // Non-admin cannot resolve a dispute.
    await seedOrder('d6', 'paid');
    await assertSucceeds(updateDoc(doc(db(BUYER), 'orders', 'd6'),
      { status: 'disputed', updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(db(BUYER), 'orders', 'd6'),
      { status: 'refunded', updatedAt: serverTimestamp() }));
  });
});

describe('re-audit: admin gate requires email_verified', () => {
  it('unverified admin email gains nothing; verified works', async () => {
    await assertFails(getDoc(doc(
      db(ADMIN, { email_verified: false }), 'listings', 'usdPaused')));
    await assertSucceeds(getDoc(doc(db(ADMIN), 'listings', 'usdPaused')));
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
  it('admin posts as literal Admin (legacy Admin Gary ok); others may not', async () => {
    await assertSucceeds(setDoc(
      doc(db(ADMIN), 'chats', 'order1', 'messages', 'ma'),
      msg({ senderId: ADMIN.uid, senderRole: 'admin',
            senderName: 'Admin' })));
    // Legacy client literal still accepted during transition.
    await assertSucceeds(setDoc(
      doc(db(ADMIN), 'chats', 'order1', 'messages', 'ma2'),
      msg({ senderId: ADMIN.uid, senderRole: 'admin',
            senderName: 'Admin Gary' })));
    await assertFails(setDoc(
      doc(db(BUYER), 'chats', 'order1', 'messages', 'ma3'),
      msg({ senderName: 'Admin' })));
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
    // Re-audit lookalikes + email-as-name: Cyrillic А, leet,
    // separators, bare Gary, and an email-shaped display name
    // are all reserved in rules, not just the client mirror.
    for (const [uid, displayName] of [
      ['new4', 'Аdmin'], ['new5', 'Adm1n'], ['new6', 'Trust-Pay'],
      ['new7', 'Gary'], ['new8', 'someone@example.com'],
      ['new9', 'АДМИН'], // all-caps Cyrillic: lower() is ASCII-only
    ]) {
      const x = { uid, email: `${uid}@example.com`, name: displayName };
      await assertFails(setDoc(doc(db(x), 'users', uid),
        { ...base, displayName, email: x.email }));
    }
  });
  it('intent onboarding choice only merchant/user', async () => {
    await assertSucceeds(updateDoc(doc(db(BUYER), 'users', BUYER.uid),
      { intent: 'merchant', updatedAt: serverTimestamp() }));
    await assertSucceeds(updateDoc(doc(db(BUYER), 'users', BUYER.uid),
      { intent: 'user', updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(db(BUYER), 'users', BUYER.uid),
      { intent: 'admin', updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(db(BUYER), 'users', BUYER.uid),
      { intent: 1, updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(db(STRANGER), 'users', BUYER.uid),
      { intent: 'merchant', updatedAt: serverTimestamp() }));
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
    // Email is never an own public name, even the caller's.
    await assertFails(setDoc(doc(db(AGENT), 'listings', 'l2'),
      { ...listing, agentName: AGENT.email }));
    await assertSucceeds(setDoc(doc(db(AGENT), 'listings', 'l2'),
      { ...listing, agentName: AGENT.name }));
  });
});

describe('H1/H3/M2 misc', () => {
  it('ping needs server time, open order, bounded expiresAt', async () => {
    await assertSucceeds(setDoc(doc(db(BUYER), 'pings', 'p1'), {
      orderId: 'order1', senderId: BUYER.uid,
      createdAt: serverTimestamp(), expiresAt: in30d(),
    }));
    await assertFails(setDoc(doc(db(BUYER), 'pings', 'p2'), {
      orderId: 'order1', senderId: BUYER.uid,
      createdAt: Timestamp.fromMillis(0), expiresAt: in30d(),
    }));
    // Missing / too-soon / far-future expiresAt all denied.
    await assertFails(setDoc(doc(db(BUYER), 'pings', 'p3'), {
      orderId: 'order1', senderId: BUYER.uid,
      createdAt: serverTimestamp(),
    }));
    await assertFails(setDoc(doc(db(BUYER), 'pings', 'p4'), {
      orderId: 'order1', senderId: BUYER.uid,
      createdAt: serverTimestamp(),
      expiresAt: Timestamp.fromMillis(Date.now() + 60 * 1000),
    }));
    await assertFails(setDoc(doc(db(BUYER), 'pings', 'p5'), {
      orderId: 'order1', senderId: BUYER.uid,
      createdAt: serverTimestamp(),
      expiresAt: Timestamp.fromMillis(Date.now() + 365 * 24 * 3600 * 1000),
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
  it('report: create open+TTL, admin read/resolve only', async () => {
    const report = {
      reporterId: BUYER.uid, listingId: 'acc1', reason: 'scam',
      createdAt: serverTimestamp(), status: 'open', expiresAt: in30d(),
    };
    await assertSucceeds(setDoc(doc(db(BUYER), 'reports', 'r1'), report));
    await assertSucceeds(getDoc(doc(db(ADMIN), 'reports', 'r1')));
    await assertFails(getDoc(doc(db(BUYER), 'reports', 'r1')));
    // Status omitted on create also reads as open.
    const noStatus = { ...report }; delete noStatus.status;
    await assertSucceeds(setDoc(doc(db(BUYER), 'reports', 'r1d'), noStatus));
    // Pre-resolved / no-TTL creates denied.
    await assertFails(setDoc(doc(db(BUYER), 'reports', 'r1b'),
      { ...report, status: 'resolved' }));
    const noTtl = { ...report }; delete noTtl.expiresAt;
    await assertFails(setDoc(doc(db(BUYER), 'reports', 'r1c'), noTtl));
    // Admin resolves; reporter cannot; content is immutable.
    await assertFails(updateDoc(doc(db(BUYER), 'reports', 'r1'),
      { status: 'resolved' }));
    await assertFails(updateDoc(doc(db(ADMIN), 'reports', 'r1'),
      { reason: 'edited' }));
    await assertFails(updateDoc(doc(db(ADMIN), 'reports', 'r1'),
      { status: 'resolved', resolvedBy: BUYER.uid }));
    await assertSucceeds(updateDoc(doc(db(ADMIN), 'reports', 'r1'), {
      status: 'resolved', resolvedAt: serverTimestamp(),
      resolvedBy: ADMIN.uid, updatedAt: serverTimestamp(),
    }));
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

  it('supportMessages: own create, owner/admin read, admin resolve only', async () => {
    const in180d = () => Timestamp.fromMillis(
      Date.now() + 180 * 24 * 60 * 60 * 1000);
    const msg = {
      userId: BUYER.uid, userName: BUYER.name, userEmail: BUYER.email,
      category: 'order', message: 'help with my order', status: 'open',
      createdAt: serverTimestamp(), expiresAt: in180d(),
    };
    await assertSucceeds(setDoc(doc(db(BUYER), 'supportMessages', 's1'), msg));
    await assertSucceeds(getDoc(doc(db(BUYER), 'supportMessages', 's1')));
    await assertSucceeds(getDoc(doc(db(ADMIN), 'supportMessages', 's1')));
    await assertFails(getDoc(doc(db(STRANGER), 'supportMessages', 's1')));
    await assertFails(setDoc(doc(db(BUYER), 'supportMessages', 's2'),
      { ...msg, userId: STRANGER.uid }));
    await assertFails(setDoc(doc(db(BUYER), 'supportMessages', 's3'),
      { ...msg, userEmail: 'other@example.com' }));
    await assertFails(setDoc(doc(db(BUYER), 'supportMessages', 's4'),
      { ...msg, status: 'resolved' }));
    await assertFails(setDoc(doc(db(BUYER), 'supportMessages', 's5'),
      { ...msg, message: 'x'.repeat(2001) }));
    await assertFails(setDoc(doc(db(BUYER), 'supportMessages', 's6'),
      { ...msg, category: 'spam' }));
    await assertFails(updateDoc(doc(db(BUYER), 'supportMessages', 's1'),
      { status: 'resolved' }));
    await assertFails(updateDoc(doc(db(ADMIN), 'supportMessages', 's1'),
      { message: 'edited' }));
    await assertSucceeds(updateDoc(doc(db(ADMIN), 'supportMessages', 's1'), {
      status: 'resolved', resolvedAt: serverTimestamp(),
      resolvedBy: ADMIN.uid, updatedAt: serverTimestamp(),
    }));
    await assertFails(deleteDoc(doc(db(ADMIN), 'supportMessages', 's1')));
  });
  it('boostChats: owner create+message bound together, admin reply, unread', async () => {
    const thread = (overrides = {}) => ({
      userId: BUYER.uid, userName: BUYER.name, userEmail: BUYER.email,
      userRole: 'user', lastMessageId: 'bm1',
      lastMessageText: 'Boost price?', lastSenderId: BUYER.uid,
      lastSenderRole: 'user', lastMessageAt: serverTimestamp(),
      userUnreadCount: 0, adminUnreadCount: 1,
      createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
      ...overrides,
    });
    const message = (overrides = {}) => ({
      senderId: BUYER.uid, senderRole: 'user', senderName: BUYER.name,
      text: 'Boost price?', createdAt: serverTimestamp(),
      ...overrides,
    });
    const sendBatch = (d, threadUid, msgId, threadData, msgData,
        { update = false } = {}) => {
      const batch = writeBatch(d);
      const threadRef = doc(d, 'boostChats', threadUid);
      if (update) batch.update(threadRef, threadData);
      else batch.set(threadRef, threadData);
      batch.set(doc(d, 'boostChats', threadUid, 'messages', msgId), msgData);
      return batch.commit();
    };

    // Message alone / thread alone: the binding rejects both.
    await assertFails(setDoc(
      doc(db(BUYER), 'boostChats', BUYER.uid, 'messages', 'bm1'), message()));
    await assertFails(setDoc(doc(db(BUYER), 'boostChats', BUYER.uid), thread()));
    // Impersonation + counter tamper + forged time.
    await assertFails(sendBatch(db(BUYER), BUYER.uid, 'bm1',
      thread({ lastSenderRole: 'admin' }),
      message({ senderRole: 'admin', senderName: 'Admin' })));
    await assertFails(sendBatch(db(BUYER), BUYER.uid, 'bm1',
      thread({ userName: 'Admin' }), message({ senderName: 'Admin' })));
    await assertFails(sendBatch(db(BUYER), BUYER.uid, 'bm1',
      thread({ adminUnreadCount: 99 }), message()));
    await assertFails(sendBatch(db(BUYER), BUYER.uid, 'bm1',
      thread(), message({ createdAt: Timestamp.fromMillis(0) })));
    await assertFails(sendBatch(db(BUYER), BUYER.uid, 'bm1',
      thread({ userEmail: 'other@example.com' }), message()));
    // Creating a thread for somebody else (user or admin).
    await assertFails(sendBatch(db(BUYER), STRANGER.uid, 'bm1',
      thread({ userId: STRANGER.uid }), message()));
    await assertFails(sendBatch(db(ADMIN), STRANGER.uid, 'bm1', {
      userId: STRANGER.uid, userName: STRANGER.name,
      userEmail: STRANGER.email, userRole: 'user',
      lastMessageId: 'bm1', lastMessageText: 'hi',
      lastSenderId: ADMIN.uid, lastSenderRole: 'admin',
      lastMessageAt: serverTimestamp(), userUnreadCount: 1,
      adminUnreadCount: 0, createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    }, {
      senderId: ADMIN.uid, senderRole: 'admin', senderName: 'Admin',
      text: 'hi', createdAt: serverTimestamp(),
    }));

    // The real first send.
    await assertSucceeds(sendBatch(db(BUYER), BUYER.uid, 'bm1',
      thread(), message()));
    await assertSucceeds(getDoc(doc(db(BUYER), 'boostChats', BUYER.uid)));
    await assertSucceeds(getDoc(doc(db(ADMIN), 'boostChats', BUYER.uid)));
    await assertFails(getDoc(doc(db(STRANGER), 'boostChats', BUYER.uid)));
    await assertFails(getDoc(doc(db(null), 'boostChats', BUYER.uid)));
    await assertFails(getDoc(
      doc(db(STRANGER), 'boostChats', BUYER.uid, 'messages', 'bm1')));

    // Mark read: only your own counter.
    await assertFails(updateDoc(doc(db(BUYER), 'boostChats', BUYER.uid),
      { adminUnreadCount: 0 }));
    await assertFails(updateDoc(doc(db(STRANGER), 'boostChats', BUYER.uid),
      { adminUnreadCount: 0 }));
    await assertSucceeds(updateDoc(doc(db(ADMIN), 'boostChats', BUYER.uid),
      { adminUnreadCount: 0 }));

    // Stranger cannot send into the thread.
    await assertFails(sendBatch(db(STRANGER), BUYER.uid, 'bmX', {
      lastMessageId: 'bmX', lastMessageText: 'spam',
      lastSenderId: STRANGER.uid, lastSenderRole: 'user',
      lastMessageAt: serverTimestamp(), userUnreadCount: 0,
      adminUnreadCount: 1, updatedAt: serverTimestamp(),
    }, {
      senderId: STRANGER.uid, senderRole: 'user',
      senderName: STRANGER.name, text: 'spam',
      createdAt: serverTimestamp(),
    }, { update: true }));

    // Admin reply: userUnread 0 -> 1, adminUnread stays 0,
    // identity snapshot untouched.
    await assertSucceeds(sendBatch(db(ADMIN), BUYER.uid, 'bm2', {
      lastMessageId: 'bm2', lastMessageText: 'Price is in chat',
      lastSenderId: ADMIN.uid, lastSenderRole: 'admin',
      lastMessageAt: serverTimestamp(), userUnreadCount: 1,
      adminUnreadCount: 0, updatedAt: serverTimestamp(),
    }, {
      senderId: ADMIN.uid, senderRole: 'admin', senderName: 'Admin',
      text: 'Price is in chat', createdAt: serverTimestamp(),
    }, { update: true }));
    // Admin cannot rewrite the owner's identity.
    await assertFails(updateDoc(doc(db(ADMIN), 'boostChats', BUYER.uid),
      { userName: 'Admin' }));
    // User marks read, then sends again: adminUnread 0 -> 1.
    await assertSucceeds(updateDoc(doc(db(BUYER), 'boostChats', BUYER.uid),
      { userUnreadCount: 0 }));
    await assertSucceeds(sendBatch(db(BUYER), BUYER.uid, 'bm3', {
      userName: BUYER.name, userRole: 'user',
      lastMessageId: 'bm3', lastMessageText: 'OK',
      lastSenderId: BUYER.uid, lastSenderRole: 'user',
      lastMessageAt: serverTimestamp(), userUnreadCount: 0,
      adminUnreadCount: 1, updatedAt: serverTimestamp(),
    }, message({ text: 'OK' }), { update: true }));
    // Immutable messages, no thread delete.
    await assertFails(updateDoc(
      doc(db(ADMIN), 'boostChats', BUYER.uid, 'messages', 'bm2'),
      { text: 'edited' }));
    await assertFails(deleteDoc(
      doc(db(ADMIN), 'boostChats', BUYER.uid, 'messages', 'bm2')));
    await assertFails(deleteDoc(doc(db(ADMIN), 'boostChats', BUYER.uid)));
  });
  it('orderFlags: admin read + acknowledge only, no create/delete', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'orderFlags', 'order1'),
        { orderId: 'order1', issues: ['fee_not_1pct'], acknowledged: false });
    });
    await assertSucceeds(getDoc(doc(db(ADMIN), 'orderFlags', 'order1')));
    await assertFails(getDoc(doc(db(BUYER), 'orderFlags', 'order1')));
    await assertFails(setDoc(doc(db(ADMIN), 'orderFlags', 'order2'),
      { orderId: 'order2', issues: [] }));
    await assertFails(deleteDoc(doc(db(ADMIN), 'orderFlags', 'order1')));
    // Acknowledgement: admin only, ack fields only.
    await assertFails(updateDoc(doc(db(BUYER), 'orderFlags', 'order1'),
      { acknowledged: true }));
    await assertFails(updateDoc(doc(db(ADMIN), 'orderFlags', 'order1'),
      { issues: [] }));
    await assertFails(updateDoc(doc(db(ADMIN), 'orderFlags', 'order1'),
      { acknowledged: 'yes' }));
    await assertSucceeds(updateDoc(doc(db(ADMIN), 'orderFlags', 'order1'), {
      acknowledged: true, acknowledgedAt: serverTimestamp(),
      acknowledgedBy: ADMIN.uid, updatedAt: serverTimestamp(),
    }));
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
  it('re-audit2: listing title/description impersonation denied', async () => {
    const base = {
      sellerId: SELLER.uid, sellerName: 'Seller',
      sellerVerified: false, category: 'game', platform: 'MLBB',
      title: 'Alt account', description: 'Clean bind',
      priceMmk: 50000, imageUrl: '', status: 'active',
      createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    };
    // Payment-redirection title / platform / description.
    await assertFails(setDoc(doc(db(SELLER), 'accountListings', 'accImp1'),
      { ...base, title: 'Admin Gary — KPay လွှဲ' }));
    await assertFails(setDoc(doc(db(SELLER), 'accountListings', 'accImp2'),
      { ...base, title: 'Ⓐⓓⓜⓘⓝ account' }));
    await assertFails(setDoc(doc(db(SELLER), 'accountListings', 'accImp3'),
      { ...base, platform: 'TrustPay' }));
    await assertFails(setDoc(doc(db(SELLER), 'accountListings', 'accImp4'),
      { ...base, description: 'Pay my KPay first, then chat' }));
    await assertFails(setDoc(doc(db(SELLER), 'accountListings', 'accImp5'),
      { ...base, description: 'TrustPay official escrow, send money' }));
    // Legit monetized wording still publishes.
    await assertSucceeds(setDoc(doc(db(SELLER), 'accountListings', 'accOk1'),
      { ...base, category: 'monetized',
        title: 'Monetized page, admin role included',
        description: 'Owner and admin role transfer, clean bind' }));
  });
});

describe('green mark: admin-granted verified', () => {
  it('user cannot self-grant on create or update; admin can', async () => {
    const NEW = { uid: 'new1', email: 'new@example.com', name: 'New User' };
    await assertFails(setDoc(doc(db(NEW), 'users', NEW.uid), {
      displayName: NEW.name, email: NEW.email, photoURL: null,
      role: 'user', verified: true,
      createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    }));
    await assertSucceeds(setDoc(doc(db(NEW), 'users', NEW.uid), {
      displayName: NEW.name, email: NEW.email, photoURL: null,
      role: 'user', verified: false,
      createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    }));
    await assertFails(updateDoc(doc(db(AGENT), 'users', AGENT.uid),
      { verified: true, updatedAt: serverTimestamp() }));
    await assertSucceeds(updateDoc(doc(db(ADMIN), 'users', AGENT.uid),
      { verified: true, updatedAt: serverTimestamp() }));
    await assertSucceeds(updateDoc(doc(db(ADMIN), 'users', AGENT.uid),
      { verified: false, updatedAt: serverTimestamp() }));
  });
  it('listing agentVerified must match real flag; admin sync ok', async () => {
    const base = {
      id: 'usdMark', agentId: AGENT.uid, agentName: AGENT.name,
      currency: 'USD', sellPrice: 5430, buyPrice: 5330,
      minAmount: 10, maxAmount: 1000, active: true,
      pricingMode: 'fixed', buyMarginPct: 0, sellMarginPct: 0,
      priceFloor: null, priceCeiling: null,
      createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    };
    // Agent not verified: claiming the mark is denied.
    await assertFails(setDoc(doc(db(AGENT), 'listings', 'usdMark'),
      { ...base, agentVerified: true }));
    await assertSucceeds(setDoc(doc(db(AGENT), 'listings', 'usdMark'),
      { ...base, agentVerified: false }));
    // Agent cannot flip own snapshot; admin sync can.
    await assertFails(updateDoc(doc(db(AGENT), 'listings', 'usdMark'),
      { agentVerified: true, updatedAt: serverTimestamp() }));
    await assertSucceeds(updateDoc(doc(db(ADMIN), 'listings', 'usdMark'),
      { agentVerified: true, updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(db(STRANGER), 'listings', 'usdMark'),
      { agentVerified: false, updatedAt: serverTimestamp() }));
  });
  it('account sellerVerified must match real flag; admin sync ok', async () => {
    const base = {
      sellerId: SELLER.uid, sellerName: 'Seller',
      category: 'game', platform: 'MLBB',
      title: 'Mark account', description: 'Clean',
      priceMmk: 50000, imageUrl: '', status: 'active',
      createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    };
    await assertFails(setDoc(doc(db(SELLER), 'accountListings', 'accMark'),
      { ...base, sellerVerified: true }));
    await assertSucceeds(setDoc(doc(db(SELLER), 'accountListings', 'accMark'),
      { ...base, sellerVerified: false }));
    await assertSucceeds(updateDoc(
      doc(db(ADMIN), 'accountListings', 'accMark'),
      { sellerVerified: true, updatedAt: serverTimestamp() }));
  });
});

describe('display-name edit + listing name sync (2026-12-22)', () => {
  it('own displayName update ok; reserved/role/verified/email pinned', async () => {
    await assertSucceeds(updateDoc(doc(db(AGENT), 'users', AGENT.uid),
      { displayName: 'Shwe Money', updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(db(AGENT), 'users', AGENT.uid),
      { displayName: 'Admin Gary', updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(db(AGENT), 'users', AGENT.uid),
      { displayName: 'someone@example.com', updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(db(BUYER), 'users', BUYER.uid),
      { displayName: 'New Name', role: 'agent', updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(db(BUYER), 'users', BUYER.uid),
      { displayName: 'New Name', verified: true, updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(db(BUYER), 'users', BUYER.uid),
      { displayName: 'New Name', email: 'other@example.com', updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(db(STRANGER), 'users', AGENT.uid),
      { displayName: 'Hijacked', updatedAt: serverTimestamp() }));
  });
  it('atomic batch renames users doc + own money listings', async () => {
    const d = db(AGENT);
    const batch = writeBatch(d);
    batch.update(doc(d, 'users', AGENT.uid),
      { displayName: 'Shwe Money Exchange', updatedAt: serverTimestamp() });
    batch.update(doc(d, 'listings', 'usd1'),
      { agentName: 'Shwe Money Exchange', updatedAt: serverTimestamp() });
    batch.update(doc(d, 'listings', 'usdPaused'),
      { agentName: 'Shwe Money Exchange', updatedAt: serverTimestamp() });
    await assertSucceeds(batch.commit());
  });
  it('atomic batch renames users doc + own account listing (incl. reserved)', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), 'accountListings', 'acc1'),
        { status: 'reserved', reservedBy: BUYER.uid,
          reservedAt: now(), reservedOrderId: 'accOrder' });
    });
    const d = db(SELLER);
    const batch = writeBatch(d);
    batch.update(doc(d, 'users', SELLER.uid),
      { displayName: 'Su Game Shop', updatedAt: serverTimestamp() });
    batch.update(doc(d, 'accountListings', 'acc1'),
      { sellerName: 'Su Game Shop', updatedAt: serverTimestamp() });
    await assertSucceeds(batch.commit());
  });
  it('listing name must equal post-batch own name; name-only keys', async () => {
    // NOTE: reuse one db() instance per batch — each db() call
    // creates a new Firestore instance, and mixing instances in
    // a WriteBatch throws invalid-argument before rules run.
    // Mismatched listing name in the batch.
    const d = db(AGENT);
    const bad = writeBatch(d);
    bad.update(doc(d, 'users', AGENT.uid),
      { displayName: 'Shwe Money', updatedAt: serverTimestamp() });
    bad.update(doc(d, 'listings', 'usd1'),
      { agentName: 'Someone Else', updatedAt: serverTimestamp() });
    await assertFails(bad.commit());
    // Reserved post-batch name (users write itself is screened).
    const bad2 = writeBatch(d);
    bad2.update(doc(d, 'users', AGENT.uid),
      { displayName: 'TrustPay Official', updatedAt: serverTimestamp() });
    bad2.update(doc(d, 'listings', 'usd1'),
      { agentName: 'TrustPay Official', updatedAt: serverTimestamp() });
    await assertFails(bad2.commit());
    // Name sync may not smuggle a price change.
    const bad3 = writeBatch(d);
    bad3.update(doc(d, 'users', AGENT.uid),
      { displayName: 'Shwe Money', updatedAt: serverTimestamp() });
    bad3.update(doc(d, 'listings', 'usd1'),
      { agentName: 'Shwe Money', sellPrice: 1, updatedAt: serverTimestamp() });
    await assertFails(bad3.commit());
    // Stranger cannot rename the agent's listing, even to the
    // stranger's own post-batch name.
    const ds = db(STRANGER);
    const bad4 = writeBatch(ds);
    bad4.update(doc(ds, 'users', STRANGER.uid),
      { displayName: 'Stranger Shop', updatedAt: serverTimestamp() });
    bad4.update(doc(ds, 'listings', 'usd1'),
      { agentName: 'Stranger Shop', updatedAt: serverTimestamp() });
    await assertFails(bad4.commit());
    // No users write in batch: renaming to an unstored name fails.
    await assertFails(updateDoc(doc(db(AGENT), 'listings', 'usd1'),
      { agentName: 'Unstored Name', updatedAt: serverTimestamp() }));
  });
  it('pending application renames in the same batch', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'agentApplications', BUYER.uid), {
        applicantId: BUYER.uid, name: BUYER.name, contact: '09-123',
        currencies: ['USD'], status: 'pending',
        createdAt: now(), updatedAt: now(),
      });
    });
    const d = db(BUYER);
    const batch = writeBatch(d);
    batch.update(doc(d, 'users', BUYER.uid),
      { displayName: 'Bee Exchange', updatedAt: serverTimestamp() });
    batch.update(doc(d, 'agentApplications', BUYER.uid),
      { name: 'Bee Exchange', updatedAt: serverTimestamp() });
    await assertSucceeds(batch.commit());
  });
});
