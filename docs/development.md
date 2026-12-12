# Local development

Run root Make targets from the repository root. `backend/.env.example` documents backend configuration without secrets. `backend/scripts/setup-local.sh` generates separate secrets; it never copies the original app's `.env`.

## Isolation

| Resource | FitTribe value |
| --- | --- |
| Docker Compose project | `fittribe-local` |
| Backend image | `fittribe-backend:local` |
| Integration-test container | `fittribe-db` |
| Test/build network | `fittribe-dev` |
| Go cache volumes | `fittribe-go-mod`, `fittribe-go-build` |
| Browser storage prefix | `fittribe` |
| API / user / admin host ports | `18081` / `18082` / `18083` |
| PostgreSQL host port | `54331` |

The API still listens on port 8081 inside its container. Docker publishes that at host port 18081. Database names remain `inhealth` and `inhealth_test` inside the separate containers.

## Frontend

Local preview uses `scripts/serve-web.py` with no-store responses. Release builds disable the old Flutter offline worker. `release-bootstrap.js` retires only its static caches and registrations; account credentials are preserved. This prevents stale navigation from requesting APIs removed by a newer MVP server.

`flutter pub get`, `flutter analyze` and `flutter test` run inside `frontend/`. The root `make web-build` creates a local-only web build. For future HTTPS deployments, explicitly pass `API_BASE_URL` and `ADMIN_WEB_URL`; never upload this localhost build as a cloud release.

The imported app uses bearer credentials in browser local storage, with health-record caches in memory. This is not HttpOnly cookie storage. Native credentials use secure storage. Cloud authorization and login validation will be reviewed in their implementation steps.

## Backend

`make -C backend test` creates/uses only the dedicated test database and runs the race detector plus vet. `make backend-stop` stops the development Compose services without deleting their data. To stop the isolated test database after verification:

```sh
docker stop fittribe-db
```

The imported worker handles image jobs and cleanup. Keep `IMAGE_ENABLED=false` for local setup. MVP mode disables image processing and deferred API routes; the local worker remains for cleanup. The prepared Cloud Run deployment does not run a continuous worker; expired previews are inaccessible but require maintenance to remove their payloads.

## Account acceptance test

After `make backend-up`, run `make account-check` from the repository root. This tests signup, duplicate/invalid credentials, saved sessions, profile edits, password changes, admin-assisted reset, restricted temporary credentials and logout everywhere. It uses the real local API and PostgreSQL, requires the generated `backend/data/admin-initial-password`, and removes its disposable account during teardown. It does not require an exercise catalog. Secrets stay in memory and are not printed.

The target is fixed to localhost port 18081. Do not point it at production. If you selected an admin password interactively instead of generating one, create the ignored password file locally with that same value before running this test; never add credentials to source control.

## Today acceptance test

After `make backend-up`, run `make today-check` from the repository root. It checks the empty dashboard, binary check-in/undo, numeric targets, persistence through a new login, seven-day totals and account isolation against the real local API. It creates and deletes two disposable accounts, requires no administrator password or seeded exercise catalog, and is fixed to localhost port 18081. Workout aggregation is separately verified in backend integration tests; start/continue shortcuts are covered in widget tests.

## Habit acceptance test

After `make backend-up`, run `make habit-check`. It verifies binary/numeric goals, weekday and target edits, current-rule streak recalculation, reminder preferences, persistence, archive timing/history and account isolation. It uses only the local API, creates two disposable accounts and deletes them at teardown. No seeded catalog or administrator credential is required.

Streaks count consecutive scheduled days under the current target and schedule. Rest days are skipped and an unfinished current day remains open until midnight IST. Editing a target or schedule recalculates historical completion without changing recorded totals. Kind and unit are fixed after creation. Archiving takes effect the next IST date (or the start date if later); the final scheduled day remains editable. The UI history dialog shows the last 30 IST dates, newest first; stored older history is retained.

## Optional broader live test

Only after `make backend-up` and test catalog preparation, run from `frontend/`:

```sh
IN_HEALTH_LIVE=1 flutter test test/live_api_smoke_test.dart
```

The inherited flag name is intentional. This test creates disposable QA accounts in the FitTribe local development database, requires a seeded catalog and the locally generated admin password file. It is not a step-1 requirement and must not target production.

## Source import

`source-provenance.json` records exact source commits and excluded files. Historical design screenshots/plans, old deployment scripts, Firebase project bindings, existing databases and credentials were not imported. Existing font licenses and runtime exercise assets were retained. Public legal pages are generated by `python3 frontend/scripts/build-legal-pages.py` from the bundled copy; review support/operator details before publication.

## MVP acceptance and catalog

After `make backend-up` and `make seed-catalog`, run `make mvp-check`. It creates two disposable accounts and checks illustrated catalog filtering, all three workout set types, tracking, persisted history, exercise metrics, immutable weekly summaries, administrator isolation and disabled peer endpoints. It removes its accounts afterward and never writes to the owner's account.

`python3 scripts/check-catalog.py` checks all 45 image hashes and catalog entries. The seed command inserts missing catalog keys only; repeat runs preserve existing exercise edits. See [catalog documentation](exercise-catalog.md).

The shipped `ConnectedState` defaults to MVP features. Some inherited regression-test fixtures explicitly enable extended features to keep legacy code covered. The older `IN_HEALTH_LIVE` smoke test exercises deferred behavior and is not the release acceptance test; use `make mvp-check` for the shipped configuration.
