# MVP release verification

Verified locally on 12 December 2026.

- Flutter analysis: no issues. Full suite: 124 passing, five opt-in live suites skipped.
- Backend race-enabled tests and Go vet passed against the isolated test database.
- Live MVP test passed: illustrated catalog, three workout types, persisted history, progress, saved summaries and account isolation.
- Catalog validation passed for all 45 optimized illustrations. Repeated seeding preserved existing records.
- Release web build passed. The owner’s existing browser session now loads all 45 exercises and the two requested daily habits.
- The previous empty library was caused by a cached legacy UI calling deferred peer endpoints. The release removes that call, retires only Flutter static caches, and preserves stored credentials. Local preview responses use no-store headers.
- Deployment scripts pass Bash syntax checks. Cloud deployment is not yet verified; a successful local check is not proof of a hosted release.

The prepared persistent architecture uses Firebase Hosting, Cloud Run and Cloud SQL. The separately authorized temporary demo uses a single VM with a two-hour absolute deletion time, a fresh database and no imported local accounts. Only HTTP/HTTPS ports are exposed. Database and API container ports remain internal. Demo data is temporary and must not be treated as durable storage.

Browser drafts remain memory-only. Reminders require an open page. Phone ownership is not verified by SMS. Peer sharing, image generation and uploads are disabled in MVP mode.
