# Step 3 verification — 12 December 2026

Scope: Today dashboard only. The complete habit-management milestone and cloud deployment remain later steps.

## Delivered behavior

- Today's scheduled habits and server-confirmed completed/scheduled count, using India Standard Time.
- Binary completion/undo and numeric daily-total entry with refreshed counts after writes. Buttons now have descriptive accessibility labels.
- Start/continue a local workout draft and browse exercises. If no catalog is published, the dashboard explains why starting a workout is unavailable. Existing drafts can still be continued.
- A seven-day progress panel showing habit completion, completed/scheduled habits, workouts, workout minutes and active days, with an explicit IST date range. `/today` supplies this data using the existing aggregate calculation, independently of the week selected on Progress.
- Missing data offers a retry instead of misleading zeros. A snapshot from an older IST date shows its date and a refresh action without stale daily check-ins. Logging from other routes no longer reuses yesterday's log version.

## Regression evidence

The backend acceptance test initially failed because `recent_progress` was absent. Frontend tests reproduced absent progress, missing/stale-data messages, missing action labels and reuse of yesterday's log version (6 instead of the current day's 2). Focused tests passed after implementation. Existing workout start/continue behavior also passed acceptance checks.

## Checks completed

- `flutter analyze --no-pub`: no issues found.
- `flutter test --no-pub --reporter expanded`: 99 passed, three opt-in live tests skipped.
- Release web build with local API/admin URLs: successful.
- `make -C backend test`: all packages passed with race detection; vet passed. The dedicated test database was used.
- `make today-check`: passed against the running local API and PostgreSQL. Verified empty state, check-in/undo, numeric thresholds, persistence through a new login, seven-day bounds and account isolation. Both disposable accounts were deleted at teardown.
- Backend Today test verified weekday schedules, future/archived habits, partial numeric progress, workout count/duration, seven-day bounds, account isolation and the 18:30 UTC / midnight IST rollover.
- Widget checks at 320- and 1440-pixel widths passed. Further checks cover retry, rejected writes preserving counts and the same draft being continued.
- Chrome review of the rebuilt app used a separate disposable account with sample habits. A binary check-in changed daily completion from 1/3 to 2/3; entering a 2000 ml total changed it to 3/3. Seven-day completion updated from 10/21 to 12/21. The date range and empty exercise catalog message rendered correctly. Logged out afterward and deleted the review account and temporary credential file.

## Boundaries

The browser check covered the desktop dashboard and real check-ins; responsive widths were checked through widget tests. Workout start/continue was checked in widgets and workout totals in backend integration tests; the local catalog remains empty until the exercise-library milestone. The retained app shell still includes inherited navigation, footer/support copy and assets for later release trimming. This is a local build, not a Google Cloud deployment.

Run locally at `http://127.0.0.1:18082`. Repeat the live dashboard test with `make backend-up` followed by `make today-check`.
