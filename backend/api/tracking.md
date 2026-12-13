# Tracking HTTP API

Base `/api/v1`. User routes require a full user bearer token or protected user cookie. Catalog administration requires the admin principal. Unknown JSON fields are rejected. Owned lookups return 404 for missing or other-user records; stale writes return 409. Dates are strict `YYYY-MM-DD` in Asia/Kolkata; timestamp inputs must contain `+05:30`. Timestamp output is IST. Numeric values use metric units.

Lists return `{ "items": [], "next_cursor": "" }`. Use `?limit=20&cursor=<UUID>`; maximum 100, stable ascending UUID order. The cursor is opaque to consumers. Where supported, `from` is inclusive and `to` exclusive, maximum 366 days; defaults cover the past 29 dates through today. Singular endpoints return the object itself, without a wrapper. Deletions return 204 with no body.

Version counters start at 1. Natural-key creates (daily logs, weight, client-UUID workouts) require explicit `expected_version: 0`; updates require the returned current version. Retrying the immediately prior natural-key PUT with the same values returns the existing row. A different body with an old version conflicts. Logs/measurements use their own version, not the parent habit version. A body is required for versioned DELETE endpoints.

## Habits

- `GET /habits`: all owned current and archived rows; pagination.
- `POST /habits` → 201: `{ "name": "Walk", "kind": "count", "unit": "steps", "target_value": 5000, "weekdays": [1,2,3,4,5], "start_date": "2026-11-01" }`. Name 1–150 bytes; unit at most 40; positive target at most 999999999; binary targets must equal 1. Kind is `binary` or `count`. Weekdays use **0 Sunday through 6 Saturday**, are unique, and contain 1–7 entries.
- `GET /habits/{id}`: own habit.
- `PATCH /habits/{id}`: `{ "expected_version": 1, "name": "Walk outside", "target_value": 6000, "weekdays": [1,3,5] }`. Supply at least one mutable field; omitted fields remain unchanged. Kind, unit, and start date are immutable. Current target/weekdays apply immediately to live historical calculations. Archived rows reject edits.
- `POST /habits/{id}/archive`: `{ "expected_version": 2 }`; archives from the next IST date (or its start date if the habit has not started yet). A repeat on an archived row is a no-op.

A habit object contains `id,user_id,name,kind,unit,weekdays,target_value,start_date,archived_from_date,version,created_at,updated_at`.

- `GET /habits/{id}/logs?from=2026-11-01&to=2026-11-08`: paginated raw logged totals. Each row includes `scheduled` evaluated from the **current** schedule/start/archive date and `completed` evaluated against the **current** target. A raw log can meet the target on an unscheduled date; aggregates count only scheduled dates.
- `PUT /habits/{id}/logs/{date}`: `{ "expected_version": 0, "value": 4500 }`; inserts/updates the daily total, never increments it. Nonnegative value at most 999999999; binary values 0 or 1 only. Editable dates are today and the preceding seven IST dates, and must fall within the habit's active dates. Off-weekday raw totals may be retained but do not contribute to scheduled completion rates.
- `DELETE /habits/{id}/logs/{date}`: `{ "expected_version": 1 }`; same edit window.

Log objects contain `id,habit_id,user_id,local_date,value,version,recorded_at`.

## Reminders

- `GET /reminders`: paginated own reminders, including current habit `weekdays`, `archived_from_date`, and `timezone: "Asia/Kolkata"` for local scheduling.
- `POST /reminders` → 201: `{ "habit_id": "UUID", "local_time": "09:00:00", "enabled": true, "timezone": "Asia/Kolkata" }`. `enabled` defaults true; timezone may be omitted and is fixed. One reminder per owned habit.
- `PATCH /reminders/{id}`: `{ "expected_version": 1, "local_time": "08:30:00", "enabled": false }`; one or both mutable fields required.
- `DELETE /reminders/{id}`: `{ "expected_version": 2 }`.

Reminder objects contain `id,user_id,habit_id,local_time,enabled,version`. This API stores scheduling preferences; Android reconciles OS reminders. No summary job or push scheduler is implied.

## Exercise catalog

- `GET /exercises`: published rows only. Filters `q` (case-insensitive name substring, max 150), `difficulty`, `muscle` (code), `equipment` (code), plus pagination.
- `GET /exercises/{id}`: published row; drafts and archived rows return 404.
- `GET /admin/exercises`: same filters plus optional `status=draft|published|archived`; omission includes all statuses.
- `GET /admin/exercises/{id}`: full current row, including pending media and first-use marker.
- `POST /admin/exercises` → 201: `{ "name": "Squat", "instructions": "Stand with feet apart...", "difficulty": "beginner", "tracking_type": "reps_load", "muscle_codes": ["legs"], "equipment_codes": [] }`. Creates a draft. Optional code lists default empty; max 30 unique codes each, 1–50 lowercase letters/digits/underscore/hyphen. Name 1–150, instructions at most 20000 bytes. Difficulty `beginner|intermediate|advanced`; tracking type `reps_load|reps_only|duration`.
- `PATCH /admin/exercises/{id}`: `{ "expected_version": 1, "name": "Back squat", "instructions": "Updated guidance" }`; any creation fields are editable, at least one required. Published text changes immediately. Archived rows reject edits. Tracking type cannot change once `first_used_at` is set by any saved workout use, even if all workouts are later deleted. Same-type updates are allowed.
- `POST /admin/exercises/{id}/publish`: `{ "expected_version": 2 }`; requires nonempty instructions, publishes current text and activates an approved pending asset, clearing its pending reference. A mismatched version conflicts. Publishing an already published row with no pending media can be a no-op; an immediate retry is accepted.
- `POST /admin/exercises/{id}/archive`: `{ "expected_version": 3 }`; removes it from the user catalog while preserving histories/selections. Cannot republish archived rows.

Public exercise objects contain `id,name,instructions,difficulty,tracking_type,muscle_codes,equipment_codes,status,published_media_asset_id,version,created_at,updated_at`. Pending image IDs are never included in these public objects. Media acquisition and private image-generation endpoints are documented separately.

## Tracked exercises

- `GET /me/tracked-exercises`: paginated selections with `id,exercise_id,name,tracking_type,status,published_media_asset_id,selected_at`. Archived selections remain visible and labeled by status.
- `PUT /me/tracked-exercises/{exercise_id}`: no body required (an empty object is accepted). Select a published exercise. Existing selections are idempotent, including one archived after selection. Returns `exercise_id,selected_at`.
- `DELETE /me/tracked-exercises/{exercise_id}`: no body. Idempotent 204. Never deletes workout logs or saved summaries.

## Workouts

`PUT /workouts/{client_uuid}` creates or replaces an owned draft atomically:

```json
{
  "expected_version": 0,
  "started_at": "2026-11-06T18:30:00+05:30",
  "exercises": [
    {
      "exercise_id": "UUID",
      "sets": [{ "reps": 8, "load_kg": 40 }]
    }
  ]
}
```

Array order determines exercise order and set numbers. Draft exercise/set arrays may be empty or omitted. Max 50 exercises, 100 sets per exercise, and 500 total sets. Started/finished timestamps cannot be in the future. New exercise references must be published. Previously referenced archived exercises may remain in draft updates or completed-workout corrections. Existing name/type snapshots are retained when replacing the body.

Typed sets (all other typed fields must be absent or null):

| Type | Set JSON | Limits |
|---|---|---|
| `reps_load` | `{ "reps": 8, "load_kg": 40 }` | reps integer 1–100000, load 0–10000 kg |
| `reps_only` | `{ "reps": 12 }` | reps integer 1–100000 |
| `duration` | `{ "duration_seconds": 60 }` | integer 1–86400 seconds |

- `POST /workouts/{id}/complete`: `{ "expected_version": 1, "finished_at": "2026-11-06T19:00:00+05:30" }`. Requires at least one exercise and at least one set in every exercise. Duration must be nonnegative and no longer than 24 hours. Completion date is the IST date of `finished_at`, within today/prior seven dates. Atomic completion increments version exactly once. Repeated/concurrent completion with the same finish time and immediately prior version returns the existing completed workout. A different finish time conflicts; use correction.
- `POST /workouts/{id}/discard`: `{ "expected_version": 1 }`; only drafts may transition to discarded. Repeated discard is a no-op. Neither drafts nor discarded sessions count in progress.
- `GET /workouts`: paginated own rows; defaults `status=completed`; accepts `status=draft|discarded`, and date range. Draft/discarded filtering uses start date where no completion date exists.
- `GET /workouts/{id}`: owned full detail.
- `PUT /workouts/{id}/correction`: same full replacement body as draft PUT, with current `expected_version` **and** `finished_at`. Only completed rows, existing completion date and new date both inside today/prior-seven window; same duration/typed-set rules as completion. Exercise snapshots remain preserved. Archived exercises can only be referenced if already present in that workout.
- `DELETE /workouts/{id}`: `{ "expected_version": 2 }`. Removes an erroneous own workout and its children within today/prior-seven window (completion date, or draft start date).

Workout objects contain `id,user_id,status,started_at,finished_at,local_date,duration_seconds,version,created_at,updated_at`. Detail/mutation responses also contain `exercises: []`; each entry has `id,session_id,user_id,exercise_id,name_snapshot,tracking_type_snapshot,sort_order,sets: []`. Each set has `id,workout_exercise_id,user_id,set_number,reps,load_kg,duration_seconds`, with unused typed fields null. History lists contain session rows without nested sets.

## Weight

- `GET /measurements`: paginated own measurements, with date range.
- `PUT /measurements/weight_kg/{date}`: `{ "expected_version": 0, "value": 70.5 }`. Positive kg at most 1000. Today/prior-seven edit window.
- `DELETE /measurements/weight_kg/{date}`: `{ "expected_version": 1 }`; same window.

Objects contain `id,user_id,metric,local_date,value,version`. No fabricated baseline or measurement is inserted.

## Today

`GET /today?date=2026-11-06` defaults to the current IST date and returns:

```json
{
  "date": "2026-11-06",
  "timezone": "Asia/Kolkata",
  "habits": [],
  "habit_totals": { "scheduled": 0, "completed": 0 },
  "workouts": { "completed": 0, "duration_seconds": 0 },
  "draft_workout": null,
  "latest_saved_summary": null
}
```

Only due habits appear, with `log_id,logged_value,log_version,completed` added. Missing logs use null values and `completed:false`. `draft_workout` is the latest draft reference (`id,started_at,updated_at,version`); `latest_saved_summary` contains only `id,week_start,period_end_exclusive,generated_at,saved_at`. No summary is generated by this read.

All successful state changes append an audit event in the same database transaction. Metadata contains changed field names only; private health values, names, set payloads, passwords, and tokens are not copied into audit JSON.
