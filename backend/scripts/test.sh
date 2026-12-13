#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
if ! docker network inspect fittribe-dev >/dev/null 2>&1; then docker network create fittribe-dev >/dev/null; fi
if docker container inspect fittribe-db >/dev/null 2>&1; then
  docker inspect --format '{{range .Config.Env}}{{println .}}{{end}}' fittribe-db | grep -q '^POSTGRES_DB=inhealth_test$' || { echo 'Container fittribe-db is not the expected test database; choose another test container.' >&2; exit 1; }
  docker start fittribe-db >/dev/null
else
  docker run -d --name fittribe-db --label fittribe.purpose=test --network fittribe-dev \
    -e POSTGRES_USER=inhealth -e POSTGRES_PASSWORD=local-test-only -e POSTGRES_DB=inhealth_test postgres:17 >/dev/null
fi
attempt=0
until docker exec fittribe-db pg_isready -U inhealth -d inhealth_test >/dev/null 2>&1; do
  attempt=$((attempt+1)); [ "$attempt" -lt 30 ] || { echo 'Test database did not become ready' >&2; exit 1; }; sleep 1
done
# Override caller environment: never run integration tests on a configured production database.
export TEST_DATABASE_URL='postgres://inhealth:local-test-only@fittribe-db:5432/inhealth_test?sslmode=disable'
./scripts/go.sh test -race -count=1 ./...
./scripts/go.sh vet ./...
