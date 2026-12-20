// TTL stamps for short-lived docs (re-audit M1): pings and
// listing reports carry expiresAt ~30 days out so a Firestore
// TTL policy on that field can delete them automatically
// (console policy itself is Gary/backend setup — the client
// only writes the field, inside the rules' bounds).
//
// Closed-key note: the rules' hasOnly lists for pings/reports
// must include 'expiresAt' (backend agent owns rules); the
// client writes exactly the documented keys plus this one.

import 'package:cloud_firestore/cloud_firestore.dart';

/// How long ping/report docs live before TTL deletion.
const Duration kDocTtl = Duration(days: 30);

/// expiresAt value for a doc written now: [now] + [kDocTtl],
/// as a Firestore Timestamp (client clock — the rules bound
/// it to roughly now+30d, so a skewed clock is rejected
/// visibly rather than silently immortal).
Timestamp ttlExpiresAt([DateTime? now]) =>
    Timestamp.fromDate((now ?? DateTime.now()).toUtc().add(kDocTtl));
