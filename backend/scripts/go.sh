#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
if ! docker network inspect fittribe-dev >/dev/null 2>&1; then docker network create fittribe-dev >/dev/null; fi
exec docker run --rm --network fittribe-dev -v "$PWD:/src" -w /src -v fittribe-go-mod:/go/pkg/mod -v fittribe-go-build:/root/.cache/go-build -e TEST_DATABASE_URL="${TEST_DATABASE_URL:-postgres://inhealth:local-test-only@fittribe-db:5432/inhealth_test?sslmode=disable}" golang:1.26 go "$@"
