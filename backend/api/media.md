# Private exercise media and image generation

All admin endpoints require an admin bearer token or configured admin cookie. They use the normal error envelope, IST timestamps, cursor pagination (20 default, 100 maximum), and optimistic exercise versions. Private storage is never statically served. Clients receive opaque signed URLs that expire after five minutes; the server rejects signatures with more than fifteen minutes remaining. URLs bind the asset ID, HTTP method, expiry, and upload/admin/published scope. Admin download scopes include the configured admin credential version. Treat signed URLs as bearer capabilities and do not share private previews. Each download checks current asset rejection state; published scope additionally requires the current published exercise/media pointer and approved state. Archiving or replacing an exercise image revokes its published URL even before expiry.

## Upload and approval

1. `POST /api/v1/admin/exercises/{id}/media-upload` with `{"mime_type":"image/png","bytes":1234,"checksum":"<64-character SHA-256 hex>"}` returns 201 asset metadata, `upload_url`, and `expires_at`. Only PNG/JPEG, 1..5,242,880 bytes, and dimensions 1..4096 on each axis are accepted. Archived exercises reject uploads. SVG/WebP are not supported.
2. `PUT upload_url` sends raw image bytes with the exact declared `Content-Type` and `Content-Length`. The server fully decodes the image, compares MIME, size and SHA-256, and stores an immutable private file. Retrying identical bytes is safe. Wrong bytes cannot replace an object, and finalized assets cannot be uploaded again.
3. `POST /api/v1/admin/media/{id}/finalize` with `{"expected_version":1}` validates the stored object and atomically marks it approved, sets `pending_media_asset_id`, and increments the exercise version. It does not publish.
4. `POST /api/v1/admin/exercises/{id}/publish` with the new `expected_version` activates pending media. The authenticated user catalog returns `media_url` for the current published image.

`GET /api/v1/admin/media/{id}` returns metadata and a signed `preview_url`; no response exposes storage keys. `DELETE /api/v1/admin/media/{id}` returns 204 and rejects the asset. Current published/pending references return 409 and cannot be discarded. Rejection immediately revokes download access; the worker removes the unreferenced file while retaining metadata. No unsigned media download is available.

## Image requests

`POST /api/v1/admin/exercises/{id}/image-generations` accepts:

```json
{"request_id":"<UUID>","expected_version":1,"prompt":"A neutral illustration of a plank exercise","style":"simple line art"}
```

Prompt length is 1..4000, style at most 200 characters. The server reserves the configured per-request cost under a locked IST calendar-month budget and creates exactly one durable job. It returns 202 generation metadata. Retrying the same `(admin_id, request_id)` and payload returns the same generation; a different exercise or body with that request ID returns 409. A new request ID is a new potentially paid generation. Insufficient available monthly funds returns 429. Disabled providers return 503 without enqueueing work.

- `GET /api/v1/admin/image-generations?exercise_id=<UUID>&cursor=<UUID>&limit=20` returns a page including candidate metadata and signed private preview URLs.
- `GET /api/v1/admin/image-generations/{id}` returns status and candidates.
- `POST /api/v1/admin/image-generations/{id}/approve` accepts `{"candidate_asset_id":"<UUID>","expected_version":1}`. It requires a succeeded generation, matching original source exercise version, matching candidate/exercise, and a non-archived exercise. Approval increments the exercise version and sets its pending image. A separate publish action is required.
- `POST /api/v1/admin/image-generations/{id}/discard` rejects succeeded unreferenced candidates; repeat is safe. Current pending/published media cannot be discarded. Queued/running/unknown generations cannot be discarded through this endpoint.

Generation states are queued, running, succeeded, failed, unknown, discarded. Responses omit provider credentials, raw provider errors, internal storage keys, and provider response bodies. No request includes user health data or user profile fields; only the administrator's illustration prompt/style and server-selected model are sent.

## Provider configuration and contract

The deployment must provide an HTTPS service implementing this exact adapter contract. This is a generic gateway contract, not a vendor-specific API integration. Configure `IMAGE_ENABLED=true`, `IMAGE_ENDPOINT`, `IMAGE_API_KEY`, `IMAGE_MODEL`, `IMAGE_MONTHLY_LIMIT`, `IMAGE_REQUEST_COST`, and `IMAGE_CURRENCY` (three uppercase letters). Costs and limits are integers in currency minor units. `IMAGE_REQUEST_COST` must represent a conservative worst-case total charge for one call, including all provider fees; successful jobs are accounted at that fixed amount. The adapter does not infer billing from model names or provider responses. Keep the gateway's maximum billed amount within that configured reservation.

The worker sends one POST to the server-configured endpoint, with `Authorization: Bearer <IMAGE_API_KEY>` and `Content-Type: application/json`:

```json
{"request_id":"<client request UUID>","model":"<configured model>","prompt":"<admin prompt>","style":"<admin style>"}
```

A successful 2xx response must be JSON:

```json
{"image_base64":"<standard base64 PNG/JPEG bytes>","mime_type":"image/png","request_id":"<provider request reference, at most 256 characters>"}
```

The worker enforces a 60-second deadline, 8 MiB response cap, full image validation, and no redirects. Explicit 4xx rejections except 408 mark failed and release reservations; the gateway must use those statuses only when no billable work occurred. Network timeouts, 408, 5xx, redirects, malformed success results, storage failures, and expired running leases mark unknown and retain reservations. There is no automatic retry for uncertain paid calls. Operators must reconcile unknown outcomes with the provider and budget ledger before any manual retry; no reconciliation or retry endpoint is exposed in this release. On success the reservation becomes spent cost atomically with candidate/job completion.

`RunWorker` polls jobs using `FOR UPDATE SKIP LOCKED` with a 120-second lease. A crashed worker's expired lease becomes unknown, rather than issuing another provider call. Multiple workers may run against the same database, but API and workers must share the same private `MEDIA_DIRECTORY` volume. Media directory and temporary files use private filesystem permissions. `MEDIA_SIGNING_KEY` is independent of user/admin authentication keys; `MEDIA_PUBLIC_BASE_URL` is the externally reachable API base origin/path (without `/api/v1`).

Cleanup runs on worker startup and every minute. It expires unsaved summary previews by removing payloads while retaining IDs/request metadata, preserves saved summaries, removes rejected and more-than-24-hour abandoned pending upload files, and cleans old filesystem orphans. Generated candidate files remain until explicit discard. Audit events record requests, worker outcomes, approvals, uploads, discards, and expiry without secrets or image payloads.
