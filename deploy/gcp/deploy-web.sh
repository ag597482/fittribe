#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/common.sh"
command -v flutter >/dev/null
command -v firebase >/dev/null
command -v gcloud >/dev/null
api_url=$(gcloud run services describe "$SERVICE" --project "$PROJECT_ID" --region "$REGION" --format='value(status.url)')
[[ "$api_url" == https://* ]] || { echo 'A deployed HTTPS API is required.' >&2; exit 1; }
curl --fail --silent --show-error "$api_url/api/v1/health/ready" >/dev/null
cd "$FITTRIBE_ROOT/frontend"
flutter pub get
flutter build web --release --no-web-resources-cdn --pwa-strategy=none \
  --dart-define="API_BASE_URL=$api_url/api/v1" --dart-define="ADMIN_WEB_URL=$ADMIN_ORIGIN"
cd "$FITTRIBE_ROOT"
firebase target:apply hosting user "$USER_SITE" --project "$PROJECT_ID"
firebase target:apply hosting admin "$ADMIN_SITE" --project "$PROJECT_ID"
firebase deploy --only hosting:user,hosting:admin --project "$PROJECT_ID"
printf 'User app: %s\nAdmin app: %s\n' "$USER_ORIGIN" "$ADMIN_ORIGIN"
