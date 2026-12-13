# FitTribe delivery roadmap

Work proceeds one step at a time at the owner's request. Imported implementation is reusable source, not evidence that later FitTribe milestones are complete.

1. **Project setup (complete):** public `ag597482/fittribe` repository; committed frontend/backend imports; visible FitTribe branding; separate local configuration; setup documentation and verification.
2. **Account access (complete locally):** phone/password signup, login/logout, profile and password change/reset verified against the local API and database. No SMS verification. See [verification](step-2-verification.md).
3. **Today (complete locally):** daily habits, check-ins, completion count, workout shortcuts and seven-day progress, with missing/stale-data handling. See [verification](step-3-verification.md).
4. **Habits (complete locally):** yes/no and numeric goals, weekday schedules, check-ins, visible streaks, edit/archive and retained history. See [verification](step-4-verification.md).
5. **Exercise library:** curated exercises with bundled illustrations, instructions and filters.
6. **Workouts:** exercise selection, sets/reps/load or duration, save and history.
7. **Progress and summaries:** consistency, workout totals, tracked-exercise charts, generate/save weekly summaries.
8. **Admin:** separate protected exercise/account administration.
9. **Google Cloud:** inspect credits and access; configure Hosting, Cloud Run, PostgreSQL, secrets, backups, budgets and deployment.
10. **Release validation:** mobile/desktop browser flows, user/admin isolation, persistence, recovery, demo and operating instructions.

Before deployment, disable deferred flows in both UI and API. Inherited peer/media/AI code remains in step 1 and is not part of the promised first-release experience. AI provider calls default to disabled. Native identifiers and signing require separate work before any mobile distribution.

Browser reminders only operate while the app is open. Review the imported support contact and privacy copy against the actual deployment before accepting public users.
