# FitTribe backend

Go/Gin API, PostgreSQL migrations and an inherited image/cleanup worker. See the [root README](../README.md) and [development notes](../docs/development.md).

- `make run`: generate private local settings if needed, then start isolated Docker Compose services.
- `make test`: integration tests with race detection, followed by vet, against `fittribe-db` only.
- `make stop`: stop development services while preserving data.
- `make logs`: inspect development logs locally; do not publish logs containing personal data.

The API listens on port 8081 inside Docker and is published on localhost port 18081. Configuration is loaded from `configs/in-health/application-<ENVIRONMENT>.yml` with environment overrides; the directory name is retained for compatibility. See `.env.example` and `api/openapi.json` for configuration and API details.

Do not copy original-app secrets or data. Generated `.env` and `data/` remain ignored. AI image generation defaults to disabled. The imported source contains features outside the planned FitTribe MVP; later steps will restrict these before public deployment.
