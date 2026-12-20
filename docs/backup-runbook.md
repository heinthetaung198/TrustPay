# TrustPay Firestore backup & restore runbook

Status: **not set up yet.** No bucket exists, nothing is scheduled.
This file + `scripts/backup-firestore.sh` are the ready-to-run
plan; setup is steps 1–3 below (one-time, ~10 minutes in Cloud
Shell / console, Gary approves, Muse runs it — Gary never needs a
laptop or the CLI himself).

What a backup must cover: `orders`, `chats` messages, `users`,
`listings`, `accountListings`, `agentApplications`, `reports`,
`orderFlags` — the money trail. A Firestore export covers
**documents only**. It does **not** include security rules,
indexes, Auth users, FCM tokens' validity, or secrets; those come
back from this repo (`firestore.rules`, `firestore.indexes.json`,
deploy order in `README.md`), Firebase Auth itself, and Secret
Manager.

## Cost note first ($0 rule)

Gary's rule: pay absolutely nothing up to ~1,000 users. Honest
picture — backups are the one place that is *nearly* $0, not
provably $0:

- **Weekly managed export to GCS (this runbook):** export reads
  are billed as Firestore document reads (the daily 50k-read free
  quota absorbs a small database whole), and the snapshot sits in
  Cloud Storage. A TrustPay-sized database is megabytes; Standard
  storage in asia-southeast1 is roughly $0.02/GB-month, so a few
  weekly snapshots round to **$0.00–$0.01/month**. The GCS Always
  Free 5 GB applies only to us-central1/us-east1/us-west1 — a US
  bucket would be inside free tier but moves the money trail
  cross-region and export/import still works; asia-southeast1 next
  to the database is the sane default for cents. Lifecycle rule
  (step 3) deletes snapshots older than 35 days so storage can
  never grow unbounded.
- **Native scheduled backups** (`gcloud firestore backups
  schedules create`, weekly, retention ≤14 weeks): no bucket/IAM
  to manage, restore creates a new database. Backup storage is
  billed per GiB-hour with **no free tier** (~$0.03/GiB-month at
  list) and each restore is billed per GiB. At megabytes this is
  also sub-cent, but it is a meter that runs even when the
  database is tiny, and the backup lives inside the same project
  (a compromised/deleted project takes backups with it).
- **PITR (point-in-time recovery):** 7-day continuous recovery,
  restore to any minute. PITR data is billed at the full stored-
  data rate with **no free tier** — roughly doubles the storage
  line, every day, whether anything goes wrong or not. Best
  recovery granularity, worst fit for the $0 rule at this scale.

**Recommendation:** weekly GCS export + 35-day lifecycle (this
runbook). Revisit PITR only when daily order volume makes "lose
up to 7 days" worse than a small always-on storage charge — that
is Gary's call, with the number in front of him. Whichever route:
the ฿150/month budget alert (`SECURITY.md` §5) is the backstop
that catches a surprise.

## One-time setup

Run in Google Cloud Shell (console → `>_` icon) or anywhere
`gcloud` is authenticated as the project owner. Pick a globally
unique bucket name; `trustpay-backups-monaddailynews` is a
suggestion, not created yet.

```bash
PROJECT=monaddailynews
BUCKET=gs://trustpay-backups-monaddailynews   # REPLACE with the real name

# 1. Private bucket next to the database, uniform IAM, public
#    access blocked at bucket level.
gcloud storage buckets create "$BUCKET" \
  --project="$PROJECT" \
  --location=asia-southeast1 \
  --uniform-bucket-level-access \
  --public-access-prevention

# 2. Firestore's own service agent needs write access to the
#    bucket, or the export fails with PERMISSION_DENIED.
PROJECT_NUMBER=$(gcloud projects describe "$PROJECT" \
  --format='value(projectNumber)')
gcloud storage buckets add-iam-policy-binding "$BUCKET" \
  --member="serviceAccount:service-${PROJECT_NUMBER}@gcp-sa-firestore.iam.gserviceaccount.com" \
  --role="roles/storage.admin"

# 3. Lifecycle: delete snapshots older than 35 days (keeps the
#    last ~5 weekly exports, storage stays bounded forever).
cat > /tmp/lifecycle.json <<'JSON'
{"rule": [{"action": {"type": "Delete"},
           "condition": {"age": 35, "matchesPrefix": ["firestore/"]}}]}
JSON
gcloud storage buckets update "$BUCKET" \
  --lifecycle-file=/tmp/lifecycle.json
```

Also confirm in the console: Cloud Storage → bucket →
**Permissions** shows no `allUsers` / `allAuthenticatedUsers`
(there must not be), and **Lifecycle** shows the 35-day delete.

## Weekly backup

Manual for now — no scheduler, no extra function, no service
account key in GitHub (each of those is a new cost/secret surface;
a weekly human/Muse run is enough at this scale, and a missed
week is visible, not silent):

```bash
BACKUP_BUCKET=gs://trustpay-backups-monaddailynews \
  scripts/backup-firestore.sh          # add --dry-run to preview
```

It exports to `gs://<bucket>/firestore/<UTC timestamp>/` and
waits for completion. Verify after each run:

```bash
gcloud storage ls gs://trustpay-backups-monaddailynews/firestore/
gcloud firestore operations list --project=monaddailynews
```

Suggested cadence: same weekday each week, plus one extra export
immediately before any risky rules/functions deploy. If weekly
manual runs start being missed, the $0 upgrade path is a GitHub
Actions cron using Workload Identity Federation (no stored key) —
design it then, don't pre-build it.

## Restore

**Import merges; it does not wipe.** Importing a snapshot into the
live database overwrites documents with the same IDs and leaves
newer documents untouched — it can resurrect deleted docs and
revert order statuses mid-trade. Never import into production as
a first move.

1. **Restore into a scratch target first** and inspect: a new
   database in the same project, or the retired
   `trustpay-7a6e2` project (check its billing/region first —
   it is a backup project, not a sandbox, until Gary says so).
   ```bash
   gcloud firestore import \
     gs://trustpay-backups-monaddailynews/firestore/<TIMESTAMP>/ \
     --project=<SCRATCH_PROJECT> --database='(default)'
   ```
   Note the trailing path: import takes the export prefix
   directory the export created.
2. Spot-check counts and a few known orders/chats in the console
   (Firestore → Data). Confirm the snapshot is the one you think
   it is before touching production.
3. Decide the production move with Gary: full import (merge
   semantics above), or copy only the affected collections with
   `--collection-ids=orders,chats` on the import. Pause trading
   first if order statuses will move backwards — tell merchants,
   finish or freeze open orders, then import.
4. After any restore: redeploy rules + indexes from this repo in
   the `README.md` order (export never carried them), confirm the
   six functions are ACTIVE, and Gary phone-tests sign-in, Orders
   and one chat before reopening.

Partial-collection export (e.g. orders only, for a quick
pre-deploy snapshot):

```bash
gcloud firestore export gs://<bucket>/firestore/<TIMESTAMP>-orders \
  --project=monaddailynews --database='(default)' \
  --collection-ids=orders,chats
```

## What this does not protect against

- Losing up to 7 days of data (weekly cadence) — PITR territory,
  see cost note.
- Auth user loss (Google sign-in accounts live in Firebase Auth;
  `users/{uid}` docs restore, the Auth records do not).
- A compromised owner account deleting bucket + database —
  mitigate via `SECURITY.md` §2 (admin account lockdown), not
  more backup tooling.
- KPay money itself: backups restore records, not kyat. The chat
  + order trail is what makes manual reconciliation possible.
