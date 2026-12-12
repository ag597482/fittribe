# MVP release verification

Verified locally on 12 December 2026.

- Flutter analysis: no issues. Full suite: 124 passing, five opt-in live suites skipped.
- Backend race-enabled tests and Go vet passed against the isolated test database.
- Live MVP test passed: illustrated catalog, three workout types, persisted history, progress, saved summaries and account isolation.
- Catalog validation passed for all 45 optimized illustrations. Repeated seeding preserved existing records.
- Release web build passed. The owner’s existing browser session now loads all 45 exercises and the two requested daily habits.
- The previous empty library was caused by a cached legacy UI calling deferred peer endpoints. The release removes that call, retires only Flutter static caches, and preserves stored credentials. Local preview responses use no-store headers.
- Deployment scripts pass Bash syntax checks. GitHub Actions passed for application revision `e96385a` and startup repair `7bdb313`.

## Hosted demo verification

Verified on 12 December 2026 at approximately 12:33 UTC:

- User site: `https://fittribe.34.180.60.223.nip.io/`; administrator origin: `https://admin.fittribe.34.180.60.223.nip.io/`.
- HTTPS certificate validation and API/database readiness passed. The user origin serves `Cache-Control: no-store`.
- A synthetic **FitTribe Demo** account was created without importing the owner's local account or records. Its two daily habits are 4,000 ml water and 5,000 steps.
- All 45 published exercises and all 45 WebP illustrations returned successfully.
- A completed 12-repetition push-up workout persisted after signing in again. The browser displayed it in Today alongside the two habits, and displayed the complete illustrated exercise library.
- User credentials were denied access to administrator endpoints (403); deferred peer endpoints returned 404 as intended.
- The visible expiry notice states `2026-12-12T17:30:00Z`, matching the platform deletion time (23:00 IST).
- Initial startup failed because the metadata service did not supply a home directory to Flutter. The repair establishes a system login environment and resumes existing source, SDK, credentials and containers. The resumed build and deployment succeeded.

The browser was left signed into the synthetic demo account for review. New users should create a cloud account; local login records were not copied. This verification covers user flows and administrator access isolation, not a new end-to-end administrator editing session.

The prepared persistent architecture uses Firebase Hosting, Cloud Run and Cloud SQL. The separately authorized temporary demo uses a single VM with an absolute deletion time, a fresh database and no imported local accounts. The owner extended this session from two hours to 23:00 IST on 12 December 2026 (`2026-12-12T17:30:00Z`); the platform confirmed this deadline and `DELETE` termination action after restart. Only HTTP/HTTPS ports are exposed. Database and API container ports remain internal. Demo data is temporary and must not be treated as durable storage.

Browser drafts remain memory-only. Reminders require an open page. Phone ownership is not verified by SMS. Peer sharing, image generation and uploads are disabled in MVP mode.
