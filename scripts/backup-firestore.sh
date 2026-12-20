#!/usr/bin/env bash
# TrustPay weekly Firestore export -> Cloud Storage.
# Runbook (bucket creation, IAM, lifecycle, restore, costs):
#   docs/backup-runbook.md
#
# Usage:
#   BACKUP_BUCKET=gs://your-bucket scripts/backup-firestore.sh [--dry-run]
#
# Env:
#   BACKUP_BUCKET  REQUIRED. e.g. gs://trustpay-backups-REPLACE_ME
#                  The placeholder below is refused on purpose:
#                  create the bucket first (runbook step 1), then
#                  pass its real name. Never commit a real bucket
#                  name that grants access by obscurity — access
#                  is IAM-controlled, the name is not a secret,
#                  but the placeholder keeps "not set up yet"
#                  impossible to miss.
#   PROJECT_ID     default: monaddailynews
#   DATABASE_ID    default: (default)
#
# The export is a point-in-time snapshot of every collection
# (documents only — NOT rules, indexes, Auth users, or secrets;
# those redeploy from this repo / Secret Manager, see runbook).
set -euo pipefail

PROJECT_ID="${PROJECT_ID:-monaddailynews}"
DATABASE_ID="${DATABASE_ID:-(default)}"
BACKUP_BUCKET="${BACKUP_BUCKET:-gs://REPLACE_ME-trustpay-backups}"
DRY_RUN=0
[ "${1:-}" = "--dry-run" ] && DRY_RUN=1

case "$BACKUP_BUCKET" in
  *REPLACE_ME*|"")
    echo "ERROR: BACKUP_BUCKET is still the placeholder." >&2
    echo "Create the bucket first (docs/backup-runbook.md step 1), then:" >&2
    echo "  BACKUP_BUCKET=gs://<your-bucket> $0" >&2
    exit 1
    ;;
  gs://*) ;;
  *)
    echo "ERROR: BACKUP_BUCKET must start with gs:// (got: $BACKUP_BUCKET)" >&2
    exit 1
    ;;
esac

# One prefix per run, UTC, sortable: firestore/2026-12-20T040000Z/
PREFIX="firestore/$(date -u +%Y-%m-%dT%H%M%SZ)"
DEST="${BACKUP_BUCKET%/}/${PREFIX}"

CMD=(gcloud firestore export "$DEST"
     --project="$PROJECT_ID"
     --database="$DATABASE_ID")

echo "Project : $PROJECT_ID"
echo "Database: $DATABASE_ID"
echo "Export  : $DEST"
if [ "$DRY_RUN" = "1" ]; then
  echo "Dry run, would execute:"
  printf '  %q' "${CMD[@]}"; echo
  exit 0
fi

command -v gcloud >/dev/null 2>&1 || {
  echo "ERROR: gcloud not found. Run this where the Google Cloud" >&2
  echo "CLI is installed and authenticated (Cloud Shell works)." >&2
  exit 1
}

# Synchronous: waits for the export operation to finish so a
# failure is visible to whoever/whatever ran this, never silent.
"${CMD[@]}"

echo "Done. Verify the snapshot landed:"
echo "  gcloud storage ls ${DEST}/"
echo "Restore steps: docs/backup-runbook.md (test into a scratch"
echo "project/database first — import merges, it does not wipe)."
