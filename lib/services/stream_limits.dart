// Firestore stream/query caps (audit 2026-12-20: 13 service
// streams, only 1 carried a limit). Every collection query the
// client listens to is capped here so a growing collection can
// never turn one screen into an unbounded read (cost + memory
// on a phone). Single-document streams (users/{uid},
// telegramLinks/{uid}, orders/{id}) need no cap — one doc is
// one doc.
//
// These are PAGINATION CAPS, not pagination: there is no
// "load more" yet. What each cap means when a collection grows
// past it (documented so nobody mistakes a cap for full data):
//
//  - Ordered queries (orders, pending applications, chat)
//    return the NEWEST docs up to the cap. Older orders drop
//    out of Orders/History, Profile trading totals and the
//    admin lists once a user/platform passes the cap; older
//    pending applications surface only after newer ones are
//    decided; chat shows only the latest messages.
//  - Unordered queries (public/my listings, account listings,
//    admin report/flag queues, approved agents) cannot use
//    orderBy without a composite index (see listings_service
//    header), so Firestore returns an arbitrary (doc-id order)
//    subset up to the cap, sorted newest-first in memory. Past
//    the cap some docs simply do not appear — including, for
//    the admin queues, possibly open reports/flags crowded out
//    by resolved ones (reports/pings self-expire via TTL,
//    which keeps that queue small). Real pagination or a
//    composite index is the fix when volume approaches a cap;
//    raising a number here only moves the cliff.
//
// Caps are sized well above current volume (soft launch,
// known merchants) and at/above what a phone list can usefully
// show at once.

/// Public Marketplace money listings (active only).
const int kPublicListingsLimit = 100;

/// An agent's own money listings (≤5 currencies in practice).
const int kMyListingsLimit = 50;

/// Public account-market listings (active; category is
/// filtered in memory AFTER this cap, so the cap covers both
/// categories combined).
const int kAccountListingsLimit = 100;

/// A seller's own account listings, every status.
const int kMyAccountListingsLimit = 50;

/// Orders per stream (buyer / agent / admin-all), newest
/// first. Also bounds Profile trading totals and unread-badge
/// listeners, which derive from these streams.
const int kOrdersLimit = 100;

/// Chat history per order: the LATEST messages, shown oldest
/// first. Older messages are not loaded.
const int kChatMessagesLimit = 200;

/// Pending agent applications in the Admin Panel, newest first.
const int kPendingApplicationsLimit = 100;

/// Admin queues: listing reports and order flags, each.
const int kAdminQueueLimit = 100;

/// Approved agents listed in the Admin Panel.
const int kApprovedAgentsLimit = 100;

/// One-shot ping cooldown lookup (pings for one order). The
/// notifyPing function re-checks the cooldown server-side, so
/// a capped client lookup can at worst miss the client-side
/// early answer, never bypass the real cooldown.
const int kPingLookupLimit = 50;

/// Support messages: a user's own list.
const int kSupportMessagesLimit = 50;

/// Boost Admin chats in the Admin Panel, newest first. Past
/// this cap the oldest threads drop out of the admin list
/// (their owners can still open them from the Boost screen).
const int kBoostChatsLimit = 100;

/// Boost chat history per thread: the LATEST messages, shown
/// oldest first. Older messages are not loaded.
const int kBoostChatMessagesLimit = 200;
