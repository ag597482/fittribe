#!/usr/bin/env bash
# Read-only checks. Credit balance and expiry must also be reviewed in Billing.
set -euo pipefail
source "$(dirname "$0")/common.sh"
command -v gcloud >/dev/null
command -v firebase >/dev/null
gcloud auth list --filter=status:ACTIVE --format='value(account)'
gcloud projects describe "$PROJECT_ID" --format='yaml(projectId,name,lifecycleState)'
gcloud billing projects describe "$PROJECT_ID"
gcloud sql instances describe "$SQL_INSTANCE" --project "$PROJECT_ID" --format='yaml(connectionName,databaseVersion,region,settings.tier,settings.backupConfiguration)'
gcloud artifacts repositories describe "$ARTIFACT_REPOSITORY" --project "$PROJECT_ID" --location "$REGION" --format='value(name)'
for binding in "$DATABASE_SECRET" "$USER_KEY_SECRET" "$ADMIN_KEY_SECRET" "$ADMIN_PASSWORD_SECRET" "$MEDIA_KEY_SECRET"; do
  gcloud secrets versions describe "${binding##*:}" --secret "${binding%:*}" --project "$PROJECT_ID" --format='value(state)'
done
firebase hosting:sites:list --project "$PROJECT_ID"
echo 'Read-only checks finished. Review credits, expiry, cost estimate and budget alerts before deployment.'
