# FitTribe MVP completion

The owner authorized completion of all remaining development in one pass on 12 December 2026. This extends the earlier step-by-step roadmap.

## Deliverable

A working browser app with accounts, Today, habits, an illustrated exercise library, workout recording/history, progress charts, saved weekly summaries, and a separate administrator interface. Reuse the existing Flutter/Go/PostgreSQL implementation and preserve existing user records.

## Implementation sequence

1. Limit the shipped UI and API to MVP features. Peer sharing, uploads and AI image jobs remain disabled; generated illustrations are bundled static assets.
2. Add a validated, idempotent exercise catalog importer. Stable illustration keys connect published database exercises to bundled WebP images. Repeat imports must preserve administrator edits and existing workouts.
3. Finish exercise selection, workout persistence/history, and accessible progress charts. Validate reps, load and duration and retain retry-safe saves.
4. Verify protected exercise/account administration, including draft/publish/archive and user isolation.
5. After implementation, import the completed assets from `agtribe/assets/fittribe/exercises`, populate the local exercise database, and verify catalog/image coverage.
6. Prepare Google Cloud deployment artifacts for Cloud Run, PostgreSQL and static web hosting. Inspect billing/project access before provisioning. Deployment is not complete until the live service is independently checked.
7. Run backend and frontend checks, live API lifecycle tests, and browser reviews at mobile/desktop sizes. Update the public repository and operating documentation with actual outcomes.

## Acceptance

- Exercise images and metadata agree; every seeded item has instructions and an appropriate tracking type.
- Completed workouts persist and update Today, history and progress; unsaved drafts are clearly identified.
- Weekly summaries preserve their saved snapshot and cannot expose another user's records.
- Deferred endpoints are unavailable in MVP mode; administrator actions require administrator credentials.
- Re-importing catalog data creates no duplicates and changes no existing exercise edits or personal records.
- Deployment scripts fail on missing configuration, use private secrets, and document cost controls and rollback.

Browser drafts are intentionally memory-only and do not survive a full browser reload. This limitation must be visible before users record a workout. Browser reminders work only while the app is open.
