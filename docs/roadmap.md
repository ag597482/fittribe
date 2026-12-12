# FitTribe delivery roadmap

The owner initially requested one step at a time, then authorized completion of remaining development in one pass on 12 December 2026. Imported implementation is reusable source, not evidence that later FitTribe milestones are complete.

1. **Project setup (complete):** public `ag597482/fittribe` repository; committed frontend/backend imports; visible FitTribe branding; separate local configuration; setup documentation and verification.
2. **Account access (complete locally):** phone/password signup, login/logout, profile and password change/reset verified against the local API and database. No SMS verification. See [verification](step-2-verification.md).
3. **Today (complete locally):** daily habits, check-ins, completion count, workout shortcuts and seven-day progress, with missing/stale-data handling. See [verification](step-3-verification.md).
4. **Habits (complete locally):** yes/no and numeric goals, weekday schedules, check-ins, visible streaks, edit/archive and retained history. See [verification](step-4-verification.md).
5. **Exercise library (complete locally):** curated exercises with bundled illustrations, instructions and filters.
6. **Workouts (complete locally):** exercise selection, sets/reps/load or duration, save and history.
7. **Progress and summaries (complete locally):** consistency, workout totals, tracked-exercise charts, generate/save weekly summaries.
8. **Admin (complete locally):** separate protected exercise/account administration.
9. **Google Cloud (scripts prepared; deployment pending active billing):** inspect credits and access; configure Hosting, Cloud Run, PostgreSQL, secrets, backups, budgets and deployment.
10. **Release validation (local checks complete; hosted checks pending deployment):** mobile/desktop browser flows, user/admin isolation, persistence, recovery, demo and operating instructions.

Deferred peer/media/AI routes and UI are disabled in the shipped MVP configuration. AI provider calls are disabled. Native identifiers and signing require separate work before any mobile distribution.

Browser reminders only operate while the app is open. The support contact is now the owner-confirmed ag597482@gmail.com. Public deployment still needs policy wording for the actual hosting and retention configuration.

See [MVP implementation plan](mvp-release-plan.md), [catalog](exercise-catalog.md) and [verification](mvp-release-verification.md).
