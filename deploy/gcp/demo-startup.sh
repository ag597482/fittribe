#!/usr/bin/env bash
# Ephemeral demo only. Compute Engine must enforce the absolute deletion time.
set -euo pipefail
# The metadata service has no login environment. Flutter needs a home directory.
# Let the system establish root's normal login environment before running tools.
if [[ -z "${HOME:-}" ]]; then
  exec runuser --login root --command "bash $(printf '%q' "$0")"
fi
exec > >(tee -a /var/log/fittribe-demo.log /dev/ttyS0) 2>&1
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq docker.io git curl unzip xz-utils zip libglu1-mesa python3 iproute2
systemctl enable --now docker
metadata() { curl -fsS -H 'Metadata-Flavor: Google' "http://metadata.google.internal/computeMetadata/v1/$1"; }
revision=$(metadata instance/attributes/fittribe-revision)
deadline=$(metadata instance/attributes/fittribe-deadline)
[[ "$revision" =~ ^[a-f0-9]{40}$ ]]
ip=$(metadata instance/network-interfaces/0/access-configs/0/external-ip)
user_host="fittribe.${ip}.nip.io"
admin_host="admin.fittribe.${ip}.nip.io"
mkdir -p /opt/fittribe
cd /opt/fittribe
if [[ ! -d source/.git ]]; then
  git clone --depth 1 https://github.com/ag597482/fittribe.git source
fi
cd source
[[ "$(git rev-parse HEAD)" == "$revision" ]] || { echo 'Release revision changed; refusing deployment'; exit 1; }
docker build -t fittribe-demo:release backend
if [[ ! -d /opt/fittribe/flutter/.git ]]; then
  git clone --depth 1 --branch 3.47.6 https://github.com/flutter/flutter.git /opt/fittribe/flutter
fi
export PATH="/opt/fittribe/flutter/bin:$PATH"
flutter config --no-analytics
cd frontend
flutter pub get
flutter build web --release --no-web-resources-cdn --pwa-strategy=none \
  --dart-define="API_BASE_URL=https://${user_host}/api/v1" \
  --dart-define="ADMIN_WEB_URL=https://${admin_host}" \
  --dart-define="DEMO_EXPIRES_AT=${deadline}"
cd /opt/fittribe
umask 077
if [[ ! -f api.env && ! -f postgres.env ]]; then
python3 - "$user_host" "$admin_host" <<'PY'
import secrets, pathlib, sys, subprocess
password = secrets.token_urlsafe(32)
admin = secrets.token_urlsafe(32)
hashed = subprocess.run(['docker','run','--rm','-i','--entrypoint','/app/password-hash','fittribe-demo:release'],input=admin,text=True,capture_output=True,check=True).stdout.strip()
pathlib.Path('postgres.env').write_text(f'POSTGRES_USER=fittribe\nPOSTGRES_DB=fittribe\nPOSTGRES_PASSWORD={password}\n')
values = dict(ENVIRONMENT='prd',LISTEN_ADDR=':8081',MVP_ONLY='true',IMAGE_ENABLED='false',DATABASE_URL=f'postgres://fittribe:{password}@fittribe-db:5432/fittribe?sslmode=disable',USER_SIGNING_KEY=secrets.token_urlsafe(48),ADMIN_SIGNING_KEY=secrets.token_urlsafe(48),MEDIA_SIGNING_KEY=secrets.token_urlsafe(48),ADMIN_ID='admin',ADMIN_PASSWORD_HASH=hashed,ALLOWED_ORIGINS=f'https://{sys.argv[1]}',ADMIN_ALLOWED_ORIGINS=f'https://{sys.argv[2]}',MEDIA_PUBLIC_BASE_URL=f'https://{sys.argv[1]}')
pathlib.Path('api.env').write_text(''.join(f'{k}={v}\n' for k,v in values.items()))
pathlib.Path('admin-password').write_text(admin+'\n')
PY
fi
[[ -s api.env && -s postgres.env ]] || { echo 'Incomplete credentials; refusing to replace existing database credentials'; exit 1; }
docker network inspect fittribe-demo >/dev/null 2>&1 || docker network create fittribe-demo
if ! docker container inspect fittribe-db >/dev/null 2>&1; then
docker run -d --name fittribe-db --network fittribe-demo --restart unless-stopped --memory 768m \
  --env-file postgres.env -v fittribe-db:/var/lib/postgresql/data postgres:17
else
  docker start fittribe-db
fi
for attempt in $(seq 1 60); do
  docker exec fittribe-db pg_isready -U fittribe -d fittribe && break
  sleep 2
done
docker run --rm --network fittribe-demo --env-file api.env --entrypoint /app/seed-catalog fittribe-demo:release
if ! docker container inspect fittribe-api >/dev/null 2>&1; then
docker run -d --name fittribe-api --network fittribe-demo --restart unless-stopped --memory 512m \
  --env-file api.env fittribe-demo:release
else
  docker start fittribe-api
fi
cat > Caddyfile <<EOF
{
  acme_ca https://acme-v02.api.letsencrypt.org/directory
}
${user_host}, ${admin_host} {
  encode gzip
  header {
    X-Content-Type-Options nosniff
    X-Frame-Options DENY
    Referrer-Policy strict-origin-when-cross-origin
    Cache-Control no-store
  }
  handle /api/* {
    reverse_proxy fittribe-api:8081
  }
  handle {
    root * /srv
    try_files {path} /index.html
    file_server
  }
}
EOF
# Bound network usage for the temporary demo; VM lifetime also has a platform limit.
device=$(ip route show default | awk '{print $5; exit}')
tc qdisc replace dev "$device" root tbf rate 5mbit burst 128kb latency 400ms
if ! docker container inspect fittribe-web >/dev/null 2>&1; then
docker run -d --name fittribe-web --network fittribe-demo --restart unless-stopped --memory 256m \
  -p 80:80 -p 443:443 -v /opt/fittribe/Caddyfile:/etc/caddy/Caddyfile:ro \
  -v /opt/fittribe/source/frontend/build/web:/srv:ro -v fittribe-caddy:/data caddy:2
else
  docker start fittribe-web
fi
echo "FitTribe demo starting: https://${user_host}"
for attempt in $(seq 1 60); do
  if curl -fsS "https://${user_host}/api/v1/health/ready"; then
    echo "FITTRIBE_DEMO_READY https://${user_host}"
    exit 0
  fi
  sleep 5
done
echo 'HTTPS readiness failed; automatic VM deletion remains scheduled.'
exit 1
