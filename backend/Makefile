.PHONY: setup run start stop logs test build fmt hash
setup:
	./scripts/setup-local.sh
run start:
	./scripts/start-local.sh
stop:
	docker compose --profile local down
logs:
	docker compose --profile local logs -f api worker
test:
	./scripts/test.sh
build:
	docker compose --profile local build
fmt:
	./scripts/go.sh fmt ./...
hash:
	docker run --rm -i -v "$(CURDIR):/src" -w /src -v fittribe-go-mod:/go/pkg/mod -v fittribe-go-build:/root/.cache/go-build golang:1.26 go run ./cmd/password-hash
