# Authentication, progress, summaries and peers

Base `/api/v1`. JSON keys are snake_case. Use `Authorization: Bearer <token>` on Android. Browser requests carry an allowed Origin. Clients selecting `X-Auth-Mode: bearer` receive a token and send it in Authorization; this mode never falls back to a cookie. Without that header, browser login retains HttpOnly cookie behavior and omits the token. All browser writes require that allowed Origin. Errors are `{ "error": { "code": "...", "message": "...", "request_id": "..." } }`.

## Authentication

- `POST /auth/signup`: `{phone,password,display_name}` → 201 `{user,token,must_change_password}` (token omitted only for cookie-mode browsers). Indian +91 mobile; password 10–128 UTF-8 bytes.
- `POST /auth/login`: `{phone,password}` → same shape, HTTP200.
- `POST /admin/auth/login`: `{admin_id,password}` → admin principal/token or browser cookie.
- `GET /auth/status`: authenticated current user, including password-change-required accounts, for startup restoration. `GET /admin/me`: authenticated config-admin identity.
- `GET /me`: current user excluding password hash. `PATCH /me`: optional `display_name`, `notification_enabled`.
- `POST /auth/change-password`: `{current_password,new_password}` → newly signed credential, all prior user tokens invalidated.
- `DELETE /auth/account`: `{current_password,confirmation:"DELETE"}` → 204 with no response body; clears the user cookie. Accepts full and password-change-required credentials. Requires the correct current password and exact uppercase confirmation; missing fields/confirmation return 422, incorrect password returns 403 `INVALID_PASSWORD`, invalid credentials return 401, and the shared authentication rate limit returns 429. Cookie writes require an allowed Origin. Deletes the account, habits/logs/reminders, workouts/exercises/sets, tracked selections, measurements, saved and preview summaries, created/redeemed invitations, peer connections/sharing, blocks, reports involving the user, and related audit entries in one transaction. Other accounts and the shared exercise catalog remain. Existing tokens stop working because their user no longer exists. No identifiable deletion tombstone is created.
- `POST /auth/logout`: local credential clearing only. `POST /auth/logout-all`: invalidate all existing user tokens. Send `{}`.
- `POST /admin/auth/logout`: local admin logout. Operator increments private admin credential version to invalidate all admin credentials.
- `GET /admin/users?phone=...`: exact lookup returning ID/name/status/version/reset flag.
- `POST /admin/users/{id}/password-reset`: `{admin_password,temporary_password,expected_credential_version,reason,request_id}`. UUID request ID deduplicates the action; reset password is never returned. Next login is restricted to auth status, password change, logout and account deletion.
- `POST /admin/users/{id}/revoke-access`: `{expected_credential_version,reason}`. `POST /admin/users/{id}/suspend`: `{reason}`.

No access-token expiry, refresh endpoint, session table, OTP or public admin signup. Each authenticated request checks current status and credential version. Local logout does not revoke a copied credential; resetting/changing password, suspension, revoke-access, logout-all or account deletion does. Browser/device storage can still be lost/cleared.

## Progress and summaries

- `GET /progress?from=YYYY-MM-DD&to=YYYY-MM-DD`: inclusive/exclusive IST date range, max366 days. Returns `{habits:{scheduled,completed,completion_rate},workouts:{completed,duration_seconds},active_days,from,to,timezone}`. Rate is null when there are no scheduled habits.
- `GET /progress/exercises/{id}?from=...&to=...`: `{exercise_id,name,tracking_type,status,metric,series}`. Series entries include session/date/finish, best load with reps at that load, total reps, elapsed duration and volume. Only completed personal workouts contribute.
- `POST /summaries/preview`: `{request_id:<uuid>,week_start:<Monday>}` → 201 snapshot. Same request/week returns the same snapshot; a different week with the same key returns409. Dates may be within the last366 days.
- `POST /summaries/{id}/save`: `{}` → immutable saved snapshot. Repeated save returns the same result.
- `GET /summaries/{id}`: own preview/saved record. Expired preview returns410.
- `GET /summaries?status=saved&limit=20&cursor=...`: `{items,next_cursor}` ordered newest generation first. Preview expiry24hours; saved records do not expire.

Snapshot fields: `id,week_start,period_end_exclusive,timezone,generated_at,source_as_of,saved_at,expires_at,status,calculation_version,payload`. Payload has current aggregate fields, `is_partial`, `habit_policy`, `previous_period`, `comparison` and frozen `tracked_exercises` series. Current-week comparison uses the same elapsed dates of the preceding week. Rates compare in percentage points. No automatic summary generation.

## Peers

- `POST /peer-connections`: `{phone}` →201 `{id,status:"pending",requested_by}`. Enter an Indian mobile number; recipient must be an active registered user and accepts/declines in Peers. No SMS. Self invitation →422; existing pending/accepted relationship →409 (crossed requests never auto-accept). Unknown/inactive/blocked target →same 404. Max20 attempts/minute per account and20 outgoing pending requests. Sharing remains disabled until separately enabled. Rejected/removed pairs can be invited again with grants reset. No phone is returned or included in audit metadata.
- `POST /peer-invites`: `{}` →201 `{id,token,expires_at}`; display/copy the token once. Max20 outstanding, expiry7days. `DELETE /peer-invites/{id}` revokes own invitation.
- `POST /peer-invites/redeem`: `{token}` →201 pending connection `{id,status,requested_by}`. The inviter then accepts; redeemer cannot approve their own request. Token single-use.
- `GET /peer-connections`: paginated `{items,next_cursor}` containing peer ID/display name, status, requester, own `sharing` and `received_sharing` flags.
- `POST /peer-connections/{id}/accept` or `/reject`: `{}`. `DELETE /peer-connections/{id}` removes relationship and grants.
- `PUT /peer-connections/{id}/sharing`: `{share_habit_rate,share_workout_count,share_active_days}`; defaults all false.
- `GET /peers/{user_id}/progress?week_start=<Monday>`: `{user_id,display_name,week_start,timezone,metrics}`. `metrics` includes only explicitly granted `habit_completion_rate`, `workout_count`, `active_days`. No phone, weight, exercise details or saved summaries.
- `PUT /blocks/{user_id}` / `DELETE /blocks/{user_id}`: block/remove block; unblock never restores a relationship.
- `POST /reports`: `{reported_user_id,reason_code,details}`; current/prior peer relationship required.
- `GET /admin/reports`: paginated report list; `PATCH /admin/reports/{id}` with `{status:"resolved"|"dismissed"}`.

Every application timestamp includes IST +05:30. JWT standard numeric issuance claims and signed-URL query values are opaque protocol data, not UI timestamps. No health values or credentials are copied into shared audit metadata.

Account erasure uses migration `002_account_deletion.sql`; do not edit the initial migration. A user-row lock serializes authenticated writes and foreign-key references. The audit deletion exception is limited to the nested account-erasure trigger and scoped records; ordinary audit updates/deletes remain rejected. Saved summaries remain immutable during normal use and are removed with their account. This API describes deletion from the application database; it makes no claim about external infrastructure backup retention.
