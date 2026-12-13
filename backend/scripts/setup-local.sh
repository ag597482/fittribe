#!/bin/sh
# Writes only FitTribe local settings. Never reads the reference project's secrets.
set -eu
cd "$(dirname "$0")/.."
umask 077
if [ -f .env ]; then
  printf '%s\n' '.env already exists; preserving it.'
  exit 0
fi
command -v docker >/dev/null || { printf '%s\n' 'Docker is required.' >&2; exit 1; }
command -v openssl >/dev/null || { printf '%s\n' 'OpenSSL is required to generate local secrets.' >&2; exit 1; }
local_admin_password=''
if [ -t 0 ]; then
  printf '%s' 'Local admin password (10–128 bytes; blank generates one): ' >&2
  previous_tty=$(stty -g)
  trap 'stty "$previous_tty"' EXIT HUP INT TERM
  stty -echo
  IFS= read -r local_admin_password || true
  stty "$previous_tty"
  trap - EXIT HUP INT TERM
  printf '\n' >&2
else
  IFS= read -r local_admin_password || true
fi
generated_password=false
if [ -z "$local_admin_password" ]; then
  local_admin_password=$(openssl rand -hex 24)
  generated_password=true
fi
local_admin_hash=$(printf '%s\n' "$local_admin_password" | docker run --rm -i \
  -v "$PWD:/src" -w /src -v fittribe-go-mod:/go/pkg/mod \
  -v fittribe-go-build:/root/.cache/go-build golang:1.26 go run ./cmd/password-hash)
local_db_password=$(openssl rand -hex 24)
local_user_key=$(openssl rand -hex 32)
local_admin_key=$(openssl rand -hex 32)
local_media_key=$(openssl rand -hex 32)
# Temporary file is private and replaced atomically only after hashing succeeds.
local_env_tmp=$(mktemp .env.tmp.XXXXXX)
trap 'rm -f "$local_env_tmp"' EXIT HUP INT TERM
cat > "$local_env_tmp" <<ENV
ENVIRONMENT=local
POSTGRES_PASSWORD=$local_db_password
DATABASE_URL=postgres://inhealth:$local_db_password@postgres:5432/inhealth?sslmode=disable
USER_SIGNING_KEY=$local_user_key
ADMIN_SIGNING_KEY=$local_admin_key
ADMIN_ID=admin
ADMIN_PASSWORD_HASH='$local_admin_hash'
ADMIN_CREDENTIAL_VERSION=1
COOKIE_SECURE=false
ALLOWED_ORIGINS=http://127.0.0.1:18082,http://localhost:18082
ADMIN_ALLOWED_ORIGINS=http://127.0.0.1:18083,http://localhost:18083
TRUSTED_PROXIES=
MEDIA_SIGNING_KEY=$local_media_key
MEDIA_PUBLIC_BASE_URL=http://127.0.0.1:18081
IMAGE_ENABLED=false
IMAGE_ENDPOINT=
IMAGE_API_KEY=
IMAGE_MODEL=
IMAGE_MONTHLY_LIMIT=0
IMAGE_REQUEST_COST=0
IMAGE_CURRENCY=USD
ENV
mv "$local_env_tmp" .env
trap - EXIT HUP INT TERM
if [ "$generated_password" = true ]; then
  mkdir -p data
  printf '%s\n' "$local_admin_password" > data/admin-initial-password
  chmod 600 data/admin-initial-password
  printf '%s\n' 'Generated admin password saved in data/admin-initial-password (private local file).'
fi
unset local_admin_password local_admin_hash local_db_password local_user_key local_admin_key local_media_key
printf '%s\n' 'Created private .env. API port: 18081; PostgreSQL port: 54331.'
