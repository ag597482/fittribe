# Step 3: Today dashboard

The owner approved the Today milestone in the delivery roadmap and requested execution after step 2. Keep the existing layout and complete daily habits, completion count, workout shortcuts and recent progress. Reuse the local FitTribe checkout and execute sequentially.

## Design

Use the authenticated `/today` response as the dashboard snapshot. Extend it with `recent_progress`, calculated by the existing aggregate function for seven IST dates ending on the snapshot date. This keeps Today independent of the week selected on the Progress page and avoids another network call. Show completed/scheduled habits, workout count/minutes and active days, with an explicit date range.

Keep binary check-ins and numeric daily totals, refreshing authoritative counts after a successful write. A missing snapshot shows a retry message; an old-date snapshot shows its date and a refresh message without presenting stale check-ins as today's actions. When logging from another route, only reuse a log version from a snapshot matching the current IST date.

Retain start/continue workout and exercise browsing. Explain when the exercise catalog is empty instead of offering a start action that cannot work. Continue a local draft even if the catalog is empty. Preserve loading/error indicators and manual refresh.

## Execution checklist

- [x] Add backend acceptance tests in `backend/internal/httpserver/today_test.go`: due schedules, archived/future habits, completed count, seven-day bounds, workouts, account isolation and IST rollover. Run `./scripts/go.sh test -run TestToday ./internal/httpserver`; first confirm missing recent progress fails.
- [x] Extend `backend/internal/httpserver/tracking_daily.go` with the seven-day aggregate inside the existing transaction. Rerun focused backend tests.
- [x] Add `frontend/test/today_dashboard_test.dart`: populated and empty snapshots at narrow/wide widths, missing/stale snapshot messaging, recent statistics, no-catalog/start/continue navigation, binary and numeric check-ins, stale log-version regression. Confirm missing behavior fails.
- [x] Update `frontend/lib/features/connected.dart` and `frontend/lib/core/connected_state.dart` to meet the design. Rerun focused tests.
- [x] Add an opt-in local live Today acceptance test with a disposable account, checking data after reload and account isolation. Delete test-created data through account teardown.
- [x] Run frontend analysis/full tests/release build, backend race tests/vet and live acceptance test. Review the built dashboard in Chrome and record the exact scope of browser verification.
- [x] Update README/roadmap and `docs/step-3-verification.md`, review the staged diff for unintended changes or credentials, commit and push the completed milestone to public main. Stop before step 4.
