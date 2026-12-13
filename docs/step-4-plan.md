# Step 4: Habit management

Execute the approved Habits milestone in the existing FitTribe checkout. Preserve the current design, IST scheduling and existing API. No exercise-library or cloud work in this step.

## Design and acceptance

- Create yes/no and numeric habits with a name, numeric target/unit, at least one weekday and optional reminder preference. Validate finite, bounded numeric values before closing the editor or sending a request.
- Show the server-calculated streak in the list and details as consecutive scheduled days. Unscheduled days do not break streaks; unfinished today does not break yesterday's streak. Current targets and schedules govern the existing calculation.
- Resolve habit details from refreshed server rows, so editing and subsequent actions use the latest values/version.
- Offer today's check-in only when the current IST snapshot contains that habit. Support binary completion/undo and numeric daily totals. A stale snapshot requests refresh; an unscheduled day is clearly labeled.
- Editing changes the name, numeric target, weekdays and reminder preference; kind and unit stay fixed after creation. Explain that target/schedule edits also affect historical completion and streak calculations.
- Archiving takes effect on the next IST date (or the habit start date if later). Existing logs remain readable. Allow the final scheduled day's check-in until the effective archive date, while preventing further edits. Keep active/archived lists and confirmation.

## Checklist

- [x] Add failing widget regressions for visible streaks, refreshed details, schedule/archive logging state and invalid numeric values. Add acceptance coverage for create/edit weekday payloads, check-in/undo, archive confirmation and history.
- [x] Update `frontend/lib/features/connected.dart` minimally to pass those tests. Keep API ownership/version checks and existing numeric limits.
- [x] Add backend lifecycle tests for create/edit/target recalculation, scheduled streaks, archive timing/history and account isolation. Existing behavior passing these tests needs no API rewrite.
- [x] Add `frontend/test/live_habits_test.dart` and `make habit-check` using disposable local accounts. Verify persisted create/edit/check-ins/streak/archive/history and clean up all test accounts.
- [x] Run frontend analysis/full tests/release build, backend race tests/vet and live acceptance. Review the rebuilt UI with a disposable account in Chrome; save screenshots and clean up.
- [x] Document results, update roadmap/README, review the staged diff, commit and push public main. The owner subsequently authorized all remaining development in one pass; continue with the remaining MVP plan.
