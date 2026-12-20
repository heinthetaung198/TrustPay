# TrustPay monitoring & alerts

Status: **nothing here is created yet.** These are the exact
console/gcloud steps for the three alerts worth having, sized to
Gary's $0 rule. Gary approves, Muse runs the steps (console or
Cloud Shell) — Gary never needs a laptop or CLI himself. Budget
alert already exists (฿150/month, alerts-only); the other two do
not.

## What the code already emits

`functions/index.js` logs structured `logger.*` only (no
`console.*`, no secrets/tokens/chat ids/message text), with a
severity contract (also in the file header):

- `logger.error` — user-visible failure / trigger will redeliver:
  trigger handler threw (`withClaim`), `reserveAccountOrder`
  500, Telegram code-redemption 500. **This is what alert 1
  counts.**
- `logger.warn` — degraded but handled (fallback taken, rate cap
  hit, dead token, suspicious order flagged). Visible in logs,
  never pages.
- `logger.info` — normal outcomes (`notify sent` with
  success/failure counts, `account reserved`, `telegram linked`).

No health-endpoint function was added, deliberately: a public
unauthenticated `health` function is trivial code but a new
abuse/cost surface (anyone can invoke it; `maxInstances: 3` caps
but does not zero the bill), it changes the deploy-by-name list,
and returning `{ok:true}` without touching Firestore proves
almost nothing — with a Firestore read it becomes a paid,
attackable read endpoint. The uptime check below (alert 3) covers
"is the app reachable", alert 1 covers "are functions failing",
and a real order + ping on Gary's phone covers the rest. Revisit
only if a future need (e.g. an external status page) pays for it.

## Alert 1 — function errors (log-based metric)

One-time, in Cloud Shell (`gcloud` authenticated, project
`monaddailynews`). Gen2 functions run on Cloud Run, so their logs
carry `resource.type="cloud_run_revision"`; the filter below
scopes to the six TrustPay services at ERROR severity.

```bash
PROJECT=monaddailynews

# Notification channel: Gary's email. (Console alternative:
# Monitoring → Alerting → Edit notification channels → Email.)
gcloud alpha monitoring channels create \
  --project="$PROJECT" \
  --display-name="Gary email" \
  --type=email \
  --channel-labels=email_address=REPLACE_WITH_GARY_EMAIL
# Note the returned channel name: projects/monaddailynews/notificationChannels/<ID>

# Log-based counter metric over ERROR logs from the six functions.
gcloud logging metrics create trustpay_function_errors \
  --project="$PROJECT" \
  --description="TrustPay Cloud Functions ERROR-severity log lines" \
  --log-filter='resource.type="cloud_run_revision"
    resource.labels.service_name=~"^(notifyneworder|notifynewmessage|notifyorderstatus|notifyping|telegramwebhook|reserveaccountorder)$"
    severity>=ERROR'
```

Service names above are the lowercased Cloud Run names Firebase
creates from the camelCase exports — verify once in Cloud Run
console → Services and fix the regex if a name differs (a wrong
name means a metric that never fires: silent failure, the exact
thing this alert exists to prevent). Test the filter first in
Logging → Logs Explorer with the same query.

Then the alert policy — console is clearest:
Monitoring → **Alerting** → **Create policy** → **Select a
metric** → search `trustpay_function_errors` (Logging-based
metrics) → condition **threshold: above 0** for **1 minute**
(any single ERROR pages; volume is tiny, a real error is always
worth Gary's eyes) → notification channel **Gary email** → name
it `TrustPay function errors` → Create.

Equivalent gcloud (alpha) if console is unavailable:
`gcloud alpha monitoring policies create --project=monaddailynews
--policy-from-file=<policy.json>` with a
`logging.googleapis.com/user/trustpay_function_errors`
`metricThreshold` condition (`COMPARISON_GT`, threshold `0`,
duration `60s`, aggregation `ALIGN_RATE`/`REDUCE_SUM`) and the
channel name from above in `notificationChannels`.

**Cost:** log-based metrics are chargeable metrics with a
150 MiB/month free allotment per billing account — one counter
metric at TrustPay volume is far inside it. Cloud Logging
ingestion has 50 GiB/project/month free. Alerting policies are
currently uncharged (Google has announced alerting charges no
sooner than Sep 2027; re-check before then). Expected: **$0**.

**Verify it fires:** after the next functions deploy, force one
ERROR in a controlled way (e.g. temporarily deploy with a broken
secret name in a quiet minute is overkill — simpler: confirm in
Logs Explorer that the metric's filter matches a past ERROR line,
and use Monitoring → Alerting → the policy → **Test
notification** for the channel). Do not ship a deliberate bug to
production to test this.

## Alert 2 — budget (already exists; verify + harden)

A ฿150/month **alerts-only** budget exists: it emails, it does
not stop spend (`SECURITY.md` §5 has the hard-action options and
why they are Gary's decision).

Verify: Google Cloud console → **Billing** → **Budgets &
alerts** → the TrustPay budget → confirm amount ฿150, scope
project `monaddailynews`, thresholds at **50% / 90% / 100%** of
actual spend (add any missing), and that alert emails go to an
inbox Gary actually reads. Budgets and budget alerts are free.
If spend ever approaches the alert, the levers are
`maxInstances` (already 3), Firestore read volume, and the
kill-switch options in `SECURITY.md` §5 — in that order.

## Alert 3 — uptime check on the live app

Console: Monitoring → **Uptime checks** → **Create uptime
check**:

- Protocol **HTTPS**, hostname `trustpay-ashen.vercel.app`,
  path `/`, check every **5 minutes**.
- Response validation: status 200 (default). Content match is
  optional — the PWA shell HTML contains `TrustPay`; adding it
  catches a wrong-site deploy, skip it if it ever false-alarms.
- Regions: leave the default set; alert policy: create one when
  prompted, notify **Gary email**, name `TrustPay site down`.
  Require failure for **≥5 minutes** before alerting so a single
  Vercel blip does not page.

**Cost:** uptime executions have a 1,000,000/month free allotment
per project; one check every 5 minutes across the default regions
is on the order of tens of thousands of executions/month.
Expected: **$0**. Note what this proves: Vercel serves the shell.
It does not prove Firestore/Auth/functions — that is alert 1 plus
Gary's phone test, by design (see health-endpoint note above).

## Weekly glance (2 minutes, no tooling)

- Firebase console → Functions: six functions ACTIVE,
  asia-southeast1, no error-rate spike.
- Logging → Logs Explorer, filter `severity>=WARNING` +
  the six services: skim `suspicious new order`,
  `account listing sync blocked`, rate-limit warnings — these are
  the fraud/abuse signals, they warn on purpose and never page.
- Billing → Reports: still ~฿0. Any line item growing is a bug
  or abuse until proven otherwise.
