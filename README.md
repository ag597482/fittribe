# FitTribe

Build healthy habits. Keep moving. See your progress.

FitTribe is a lightweight fitness and habit-tracking web app built with Flutter, Go and PostgreSQL. It starts from the owner's existing In Health implementation, with a separate public repository and local development environment.

**Status: step 3 — Today dashboard verified locally.** Accounts and the daily dashboard work against the local API and database. Today shows scheduled habits, check-ins and completion counts, workout shortcuts, and progress over the last seven IST dates. No SMS verification is included. The inherited app includes more features than the agreed first release; feature trimming and remaining acceptance checks belong to the next steps. No FitTribe cloud deployment exists yet.

## Repository

| Folder | Purpose |
| --- | --- |
| `frontend/` | Flutter user/admin web application, assets and tests |
| `backend/` | Go API, PostgreSQL migrations, local Docker setup and tests |
| `deploy/gcp/` | Google Cloud deployment target and preparation notes |
| `docs/` | Scope, branding, setup and source provenance |

## Start locally

Requirements: Docker Desktop running, Flutter stable compatible with Dart 3.13+, Python 3, Git and OpenSSL. Go 1.26 runs inside Docker for backend commands.

Start the backend from the repository root:

```sh
make backend-up
```

First startup generates private local secrets. Interactive setup prompts for an admin password; a generated password is stored only in ignored `backend/data/admin-initial-password`. Do not commit or share this file or `backend/.env`.

Build the web app:

```sh
make web-build
```

Serve user and admin sites in two separate terminals:

```sh
make web-user
```

```sh
make web-admin
```

- User: http://127.0.0.1:18082
- Admin: http://127.0.0.1:18083
- API: http://127.0.0.1:18081/api/v1
- API readiness: http://127.0.0.1:18081/health/ready
- Local PostgreSQL: `127.0.0.1:54331`

These ports, Docker project names, test containers and browser-storage keys are separate from the original app. The local admin ID is `admin`. No production credentials or existing account data were imported.

## Verify

```sh
make frontend-check
make backend-check
```

Backend tests use a dedicated `fittribe-db` test container and never the development database. After starting the local backend, `make account-check` exercises accounts and `make today-check` exercises the daily dashboard using disposable accounts, then deletes them. All three live Flutter tests are opt-in and skipped by default; see [development notes](docs/development.md), [step 2 verification](docs/step-2-verification.md) and [step 3 verification](docs/step-3-verification.md).

## Release scope

The first web release targets accounts, daily habits, an exercise library, workout logging, progress, saved weekly summaries and minimal admin controls. AI coaching, generated images, uploads, peer-sharing navigation, nutrition and store publishing are deferred. See the [step-by-step roadmap](docs/roadmap.md).

Existing font licenses are preserved in `frontend/assets/fonts/`. Internal Go module, Dart package, Android identifiers and configuration-folder names remain inherited for now; visible app copy uses FitTribe. See [source provenance](docs/source-provenance.json) and [branding](docs/branding.md).

The proposed Google Cloud project is `gdp-event-ay3u3u`. Credit eligibility, costs and permissions must be checked during deployment preparation. No Firebase project binding or automatic deployment is configured.
