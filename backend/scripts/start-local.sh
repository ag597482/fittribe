#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
if [ ! -f .env ]; then ./scripts/setup-local.sh; fi
exec docker compose --profile local up --build -d
