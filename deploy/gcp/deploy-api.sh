#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/common.sh"
command -v gcloud >/dev/null
[[ -z "$(git -C "$FITTRIBE_ROOT" status --porcelain)" ]] || { echo 'Commit the reviewed release before deploying.' >&2; exit 1; }
revision=$(git -C "$FITTRIBE_ROOT" rev-parse --short=12 HEAD)
image="$REGION-docker.pkg.dev/$PROJECT_ID/$ARTIFACT_REPOSITORY/api:$revision"
gcloud builds submit "$FITTRIBE_ROOT/backend" --project "$PROJECT_ID" --tag "$image"
# Use the same tested image for schema migrations and idempotent catalog seeding.
gcloud run jobs deploy fittribe-seed --project "$PROJECT_ID" --region "$REGION" \
  --image "$image" --command /app/seed-catalog --service-account "$RUNTIME_EMAIL" \
  --set-cloudsql-instances "$SQL_CONNECTION" --set-secrets "DATABASE_URL=$DATABASE_SECRET" \
  --tasks 1 --max-retries 0 --task-timeout 180s --memory 512Mi --cpu 1
gcloud run jobs execute fittribe-seed --project "$PROJECT_ID" --region "$REGION" --wait
# Image uploads are disabled; MEDIA_PUBLIC_BASE_URL is unused in MVP mode.
gcloud run deploy "$SERVICE" --project "$PROJECT_ID" --region "$REGION" \
  --image "$image" --service-account "$RUNTIME_EMAIL" --allow-unauthenticated \
  --add-cloudsql-instances "$SQL_CONNECTION" --set-secrets "$SECRET_BINDINGS" \
  --set-env-vars "ENVIRONMENT=prd,LISTEN_ADDR=:8081,MVP_ONLY=true,IMAGE_ENABLED=false,ADMIN_ID=$ADMIN_ID,ALLOWED_ORIGINS=$USER_ORIGIN,ADMIN_ALLOWED_ORIGINS=$ADMIN_ORIGIN,MEDIA_PUBLIC_BASE_URL=$USER_ORIGIN" \
  --port 8081 --cpu 1 --memory 512Mi --concurrency 4 --min-instances 0 --max-instances 2 --timeout 30s
api_url=$(gcloud run services describe "$SERVICE" --project "$PROJECT_ID" --region "$REGION" --format='value(status.url)')
curl --fail --silent --show-error "$api_url/api/v1/health/ready"
printf '\nAPI URL: %s\n' "$api_url"
