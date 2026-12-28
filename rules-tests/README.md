# TrustPay Firestore rules tests

## Boost Admin chat update (2026-12-28)

- `boostChats/{uid}` + `messages/{messageId}`: owner/admin
  only, thread+message bound via `getAfter`, exact unread
  counters, mark-read own side only, no impersonation, no
  delete. Suite now includes a Boost test (44 total).
  **Emulator not run on the VM** — run in Cloud Shell
  (`npm install --legacy-peer-deps && npm test`) before
  publishing. Deploy order: backend push → emulator →
  publish rules → deploy `notifyBoostMessage` by name →
  client push.

## Re-audit residuals update (2026-12-20, backend pass)

Rules + functions changed together; **nothing deployed in this
pass**. Where this README's older sections disagree, this
section wins:

- **Dispute freeze:** `disputed` only from
  `paid`/`confirmed`/`agent_sent` (buyer/agent/admin).
  Pre-payment dispute is denied; admin resolves
  disputed → completed (account listing sold) / cancelled /
  refunded (listing back to active). Generic admin Close to
  completed is the explicit sold choice.
- **Function-only reserve:** no client may create an account
  order or set a listing `reserved` (buyer/seller/admin all
  denied). `reserveAccountOrder` (Admin SDK) creates the order
  and stamps `reservedBy`/`reservedAt`/`reservedOrderId`
  atomically. Seller/admin client updates may only leave
  stamps unchanged or delete them while moving to
  active/sold — never forge one. Legacy reservations without
  `reservedOrderId` never auto-flip; admin releases manually.
- **Admin gate:** email **and** `email_verified == true`.
- **TTL fields:** `pings` and `reports` creates require
  `expiresAt` in (now+7d, now+35d) — client writes now+30d.
  `reports` create carries `status: 'open'`; admin-only update
  of `status`/`resolvedAt`/`resolvedBy`/`updatedAt`.
  `orderFlags` admin-only acknowledgement update
  (`acknowledged`/`acknowledgedAt`/`acknowledgedBy`/
  `updatedAt`); still no client create/delete for either.
- **FCM token cap:** 512 chars (was 1000).
- Suite is now 33 tests. **Not run on an emulator in this
  pass** (no firebase CLI / Java on the VM); offline
  `sanity-check.mjs` passes. Deploy order is critical —
  functions first, then rules, then client (SECURITY.md).

---

Hardening pass: 2026-12-20, security audit area A
(`~/workspace/your_files/trustpay-security-audit.md` — C1, C2, C3,
C4, H1, H3, H4, M2). Only `../firestore.rules` was changed;
nothing was published/deployed.

## Tooling status (honest)

- This machine has **node v24** but **no `firebase` CLI and no
  Java** (`which firebase java` → neither found), so the Firestore
  emulator **could not run** and the rules have **not** been
  compiled by Firebase yet.
- `node rules-tests/sanity-check.mjs` — offline, dependency-free:
  balanced delimiters, no `.exists` property misuse, and presence
  of every audit clause (so a future edit cannot silently drop
  one). **Run 2026-12-20: all checks passed.** This is not a
  substitute for the emulator.
- `rules.test.mjs` — `@firebase/rules-unit-testing` suite encoding
  the matrix below. Written but **NOT RUN**. Before publishing
  the rules, on a machine with Java:
  `cd rules-tests && npm install && npm test`
  (starts the Firestore emulator via `firebase emulators:exec`;
  no `firebase.json` emulator block needed for `--only firestore`
  with an explicit project, but add one if your CLI insists).
- First real compile is still the Firebase console publish
  validation or the emulator run above. Do not publish to
  production before one of those passes **and** the client
  changes below are live (or shipped in the same release).

## Client / function compatibility (integrated 2026-12-20)

The rules, client and functions were reconciled in one pass;
every client write in `lib/services` was checked against the
closed key sets above. Status of the original required list:

1. **Money listing create — server timestamps (H1).** Done:
   `Listing.toMap()` + `ListingsService.addListing` stamp
   `createdAt`/`updatedAt` with `FieldValue.serverTimestamp()`.
2. **Telegram link code — server `createdAt` (H1).** Done, and
   the webhook now derives expiry from `createdAt + 15m`
   (`linkCodeStatus`), never trusting client `expiresAt`
   (rules still bound it to `(now, now+20m)`).
3. **Account reserve stamps (C3).** Done:
   `reserveAndCreateOrder` writes `reservedBy`/`reservedAt`.
4. **Seller locked while reserved (C3).** Done:
   `OrdersService.updateOrderStatus` no longer batches any
   listing write — buyer Received, admin Close, seller reject
   and expiry cancel are a single order-status update, and
   `notifyOrderStatus` (Admin SDK, `reservedBy == buyer`
   guard) flips the listing sold/active and clears the reserve
   stamps. Mark-sold/delete UI is hidden while reserved
   (seller delete is active-only). **Deploy order matters:**
   the updated function must be live before/with these rules,
   or a completed/cancelled account order leaves its listing
   reserved until the function catches up.
5. **Names are the user's own name (H4/C4).** Done: one helper,
   `ownDisplayName` (`lib/name_screening.dart`), sends
   `displayName ?? label` (never email) screened/capped at 60 —
   label is `'Agent'` (listings + agent chat), `'Seller'`
   (account listings), `'Buyer'` (buyer chat), never localized
   and never a legacy typed shop name (dashboard drops
   `existing.agentName`; `ListingsStore` overrides the legacy
   post-listing typed name when signed in). Chat admin sends
   the literal `'Admin Gary'`, which rules accept for the
   admin only. Legacy listings: pause/resume and seller
   mark-sold have narrow status-only clauses so a typed shop
   name / localized sellerName cannot strand them; a full edit
   rewrites the name to the owner's own name.
6. **Function reserver guard (C2/C3).** Done:
   `canSyncAccountListing` requires `reservedBy == buyerId`
   when stamped, sync clears `reservedBy`/`reservedAt`, and
   new-order validation flags `listing_reserved_by_other`.
7. **Reports / order flags.** `reports/{id}`: create by the
   reporter (closed keys, reason ≤500, listing must exist and
   not be their own), admin read only, immutable.
   `orderFlags/{id}`: function-written, admin read only, no
   client write. `users` role flips and `agentApplications`
   create/decide carry `updatedAt == request.time`.
8. Notifications need no client change: FCM tokens / Telegram
   links are owner-read-only for clients, functions use the
   Admin SDK. Chat system lines are local-only UI strings;
   `ChatService` writes `isSystem: false` always.

## Design decisions worth knowing

- **Floating price check (C2):** rules cannot see the live
  reference rate, so a floating order's price must be within
  **±15% of the listing's stored snapshot price** for that
  direction and inside the agent's floor/ceiling. Fixed listings
  require the exact stored price. Trade-off: if the reference
  moves >15% since the agent last saved the listing, orders are
  denied until the agent re-saves (which refreshes the snapshot).
  Agent-confirm still protects the agent inside the band.
- **Fee/total arithmetic (C2):** `exchangeMmk` must equal
  `amount × MMK-per-unit` at the order price within
  `2 + 0.1%` (THB inverts: `100000 / price`); fee must be 1% of
  exchange ±1 MMK; buy `total = exchange + fee = payMmk`, sell
  `total = exchange - fee`, account `total = exchange + fee`.
  Amount must be within listing min/max (0.1% tolerance for the
  Buy pay→amount rounding).
- **Account order vs reserve timing (C2/C3):** rules read the
  pre-transaction listing, so an order created in the reserve
  transaction sees `active`; an order created after reserving
  must match `reservedBy == buyer`. Rules still cannot prove a
  sibling order exists for a bare reserve — a griefer can reserve
  (now attributable via `reservedBy`/`reservedAt`) but cannot
  edit/delete it, the seller cannot sabotage it, and only
  admin/function can release it. Full prevention = callable
  function doing reserve+order (future work). A stronger rules
  option exists (`reservedOrderId` + `getAfter()` on the order)
  but was not adopted: untested `getAfter` semantics plus another
  client field, for a flow the function route solves cleanly.
- **Rate limiting (H3):** rules cannot count writes. Implemented:
  closed key sets + size caps on every client write, server
  timestamps (ping cooldown unforgeable), bounded telegram-code
  expiry, pings only on open orders, generous value caps
  (price/amount/total ≤ 10^12, listing prices ≤ 10^7). Not
  implemented (needs client+function work, deliberately not
  half-done in rules): per-user last-write throttle docs — design
  if wanted: `rateLimits/{uid}` written in the same batch as the
  create, rules require `lastOrderAt < request.time - 10s` etc.
  That forces every create path into a batch and breaks offline
  queueing; App Check + a function-side throttle is the better
  route. Spam orders/messages by a signed-in account remain
  possible until then, but each order now has to be a real,
  correctly-priced order against a real listing.
- **Reserved names (H4):** substring screen
  `admin|trustpay|trust pay|official|support|moderator|system|escrow`
  on lower-cased display/agent/seller/sender names, admin exempt.
  A user can still call themselves e.g. "Gary" — chat UI labels
  the real admin by `senderRole`, and rules pin that role to the
  trade slot, so the impersonation that matters (system line /
  admin role / "Admin Gary" name) is closed.
- **Legacy docs:** pre-existing docs that violate new field rules
  (typed agentName, client-clock createdAt, missing updatedAt,
  wrong users.email) remain readable per read rules. Narrow
  status-only clauses keep legacy listing pause/resume and
  account mark-sold working; a full edit re-validates the whole
  doc and rewrites the name to the owner's own name. Order
  status updates only require a fresh server `updatedAt`, so
  in-flight trades are not stranded. Role flips
  (`agent-pending`, admin approve) write `{role, updatedAt}`
  and keep working on legacy user docs.

## Test matrix (encoded in rules.test.mjs unless noted)

Actors: public (signed out), buyer, agent (listing owner),
seller (account owner), stranger (signed in, not a participant),
admin (Gary's email). TS = server timestamp.

### C1 — listings read
| Case | Expect |
|---|---|
| public/stranger read active listing | allow |
| public/stranger read paused listing | deny |
| owner/agent, admin read paused listing | allow |
| public/stranger read reserved/sold account listing | deny |
| seller, admin, reserving buyer read reserved account listing | allow |

### C2 — order create validation
| Case | Expect |
|---|---|
| buy order matching fixed listing (price/amount/fee/total/pay) | allow |
| sell order matching fixed listing (total = exchange − fee, no payMmk) | allow |
| THB lakh buy (฿620 → unit 100000/620) | allow |
| floating order price within ±15% of snapshot, inside bounds | allow |
| floating order price beyond ±15% / outside floor-ceiling | deny |
| fixed order price ≠ listing sell/buy price | deny |
| total/fee/exchange arithmetic wrong (incl. fee 0, total 1) | deny |
| amount below min / above max | deny |
| listing missing / paused / currency mismatch / agentId ≠ listing owner / agentName mismatch | deny |
| agentId not an approved agent (role revoked / no user doc) | deny |
| account order matching listing (price=amount=exchange=priceMmk, fee 1%, title/category/platform/seller exact) | allow |
| account order wrong price/title/seller, or vs listing reserved by someone else | deny |
| extra unknown field, status ≠ pending_agent, buyerId ≠ caller, self-trade | deny |

### C3 — account reserve / seller lock
| Case | Expect |
|---|---|
| reserve tx: active→reserved + reservedBy=buyer + reservedAt/updatedAt=TS + valid order | allow |
| reserve without stamps, stamps for someone else, seller reserving own | deny |
| seller edit/reprice/status-move/delete while reserved | deny |
| seller mark sold / edit while active; seller delete while active | allow |
| seller delete while sold; seller set status=reserved | deny |
| admin move reserved→active/sold; admin delete reserved | allow / deny |

### C4 — chat
| Case | Expect |
|---|---|
| participant message, own name, correct trade role, isSystem=false, TS | allow |
| isSystem=true (forged system line) | deny |
| senderName "Admin Gary" / someone else's name / reserved name | deny |
| senderRole not matching trade slot; senderId ≠ caller; extra field; text >2000 | deny |
| stranger read/write; message on completed/cancelled order | deny |
| message update by anyone; delete by non-admin | deny |

### H1 — server timestamps
| Case | Expect |
|---|---|
| createdAt/updatedAt = TS on users/listings/orders/accountListings/applications/chat/pings/telegram codes | allow |
| backdated or future client timestamp in any of those | deny |
| order status update without fresh TS updatedAt | deny |
| listing createdAt changed on edit | deny |

### H3 — caps / spam surface
| Case | Expect |
|---|---|
| oversized strings (name/text/title/description/contact/note/token/userAgent), unknown extra fields | deny |
| ping on open order with TS; ping forged time / on closed order / by stranger | allow / deny |
| telegram code 16–64 chars, expiry in (now, now+20m); longer expiry, other uid, used=true | allow / deny |
| application currencies empty / >5 / unknown currency | deny |

### H4 — identity
| Case | Expect |
|---|---|
| users create email = token email, plain name, role user/agent-pending | allow |
| users create email ≠ token, reserved display name, role agent/admin, name >80 | deny |
| own update changing role/email/createdAt | deny |
| self user→agent-pending role-only; admin role-only approve; admin granting admin to someone else | allow / allow / deny |
| listing agentName / account sellerName = own name; = "TrustPay Official" | allow / deny |
| application decision fields written by applicant; admin decision with decidedBy≠admin | deny |

### M2 / misc
| Case | Expect |
|---|---|
| fcm token owner read/write ≤500 chars; admin/stranger read; token >500 | allow / deny / deny |
| telegram link owner read/delete; admin read; client create/update | allow / deny / deny |
| order transitions: buyer paid, agent confirm/reject, admin close, expiry after window | allow (unchanged) |
| illegal transitions (buyer confirms receipt of own payment, early expiry, terminal reopen) | deny (unchanged) |
| cancelReason on non-cancelled order; rejected by non-agent; expired from paid | deny |
| default deny: any unmatched collection | deny |
