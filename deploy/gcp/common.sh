#!/usr/bin/env bash
set -euo pipefail
FITTRIBE_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
if [[ -f "$FITTRIBE_ROOT/deploy/gcp/.env" ]]; then
  set -a
  source "$FITTRIBE_ROOT/deploy/gcp/.env"
  set +a
fi
for key in PROJECT_ID REGION SERVICE ARTIFACT_REPOSITORY SQL_INSTANCE RUNTIME_SERVICE_ACCOUNT USER_SITE ADMIN_SITE ADMIN_ID DATABASE_SECRET USER_KEY_SECRET ADMIN_KEY_SECRET ADMIN_PASSWORD_SECRET MEDIA_KEY_SECRET; do
  [[ -n "${!key:-}" ]] || { echo "Missing $key; configure deploy/gcp/.env" >&2; exit 1; }
done
[[ "$USER_SITE" != "$ADMIN_SITE" ]] || { echo 'User and admin sites must differ.' >&2; exit 1; }
for key in PROJECT_ID REGION SERVICE ARTIFACT_REPOSITORY SQL_INSTANCE RUNTIME_SERVICE_ACCOUNT USER_SITE ADMIN_SITE; do
  [[ "${!key}" =~ ^[a-z][a-z0-9-]+$ ]] || { echo "Invalid resource name: $key" >&2; exit 1; }
done
for key in DATABASE_SECRET USER_KEY_SECRET ADMIN_KEY_SECRET ADMIN_PASSWORD_SECRET MEDIA_KEY_SECRET; do
  [[ "${!key}" =~ ^[a-zA-Z0-9_-]+:[1-9][0-9]*$ ]] || { echo "Use a pinned secret version for $key" >&2; exit 1; }
done
RUNTIME_EMAIL="$RUNTIME_SERVICE_ACCOUNT@$PROJECT_ID.iam.gserviceaccount.com"
SQL_CONNECTION="$PROJECT_ID:$REGION:$SQL_INSTANCE"
USER_ORIGIN="https://$USER_SITE.web.app"
ADMIN_ORIGIN="https://$ADMIN_SITE.web.app"
SECRET_BINDINGS="DATABASE_URL=$DATABASE_SECRET,USER_SIGNING_KEY=$USER_KEY_SECRET,ADMIN_SIGNING_KEY=$ADMIN_KEY_SECRET,ADMIN_PASSWORD_HASH=$ADMIN_PASSWORD_SECRET,MEDIA_SIGNING_KEY=$MEDIA_KEY_SECRET"
