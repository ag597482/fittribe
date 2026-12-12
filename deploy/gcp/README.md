# FitTribe Google Cloud deployment

Target project: `gdp-event-ay3u3u` (the owner's latest project). The temporary demo VM has been provisioned; see `docs/mvp-release-verification.md` for application verification. The persistent hosting scripts remain unexecuted. No production credentials or Firebase bindings are committed.

## Architecture

### Temporary demo

The owner selected a short-lived demo using available event credit. `demo-create.sh` creates one `e2-medium` VM in `asia-south1-a` with an absolute two-hour deletion deadline and an auto-deleting 20 GB standard boot disk. `demo-startup.sh` builds the reviewed commit, seeds a fresh PostgreSQL database with the 45 exercises, and serves the user/admin sites over Caddy HTTPS with nip.io hostnames. The visible app banner states the deletion deadline. Local accounts and private data are not uploaded.

For the 12 December 2026 session, the owner subsequently extended the deadline to **23:00 IST / 17:30 UTC that day**. Compute Engine's termination time and the `fittribe-deadline` metadata both use `2026-12-12T17:30:00Z`. Changing the platform termination time requires stopping the VM first; restart it only after both values agree. The default creation script still limits new demos to two hours.

The dedicated network exposes only TCP 80/443 to the demo VM. PostgreSQL and API ports stay on the Docker network. The VM has no service account, no Google API scopes, no SSH ingress, and blocks project SSH keys. Fresh random secrets are generated on the VM without printing them. Outbound bandwidth is limited to 5 Mbit/s for the demo. Compute Engine enforces deletion even if the guest script fails; there is no restart that extends the deadline. Confirm available credit, deadline, public web access, certificate issuance and deletion of demo data before running this script. This is a disposable demonstration, not durable hosting.

The network/subnet/firewall metadata can be removed after automatic VM deletion; no disks, static IP reservations, snapshots, load balancers or managed database instances should remain. Verify the VM and disk are actually gone in Google Cloud Console after the deadline. Do not restart or extend the VM past the credit expiry without a new budget decision.

### Persistent hosting

- Two Firebase Hosting sites serve the same release: one user origin and one administrator origin. The Flutter app selects administrator entry by its configured origin; the API independently enforces roles.
- One Cloud Run service runs the Go API with request-based execution, zero minimum instances, a maximum of two instances per revision, 512 MiB memory and concurrency four.
- Cloud SQL PostgreSQL stores accounts, habits, workouts and summaries. Use PostgreSQL 17, the same region as Cloud Run, and an appropriately sized Enterprise edition instance after reviewing the price estimate. A small single-zone instance is suitable for a limited demo, not an availability guarantee.
- Secret Manager supplies pinned versions of database credentials, independent signing keys and the administrator password hash.
- A finite Cloud Run job migrates the database and imports the bundled exercise catalog before the API revision is deployed. Re-running it preserves existing exercises and personal records.
- Exercise illustrations are static Hosting assets. Peer sharing, uploads and image-generation routes are disabled. No image-provider key is required.

Cloud Run's minimum of zero does not make Cloud SQL free: database compute/storage, backups, image storage, builds and network use can still incur costs. Configure project budget alerts and review them; alerts alone are not a spending cap. Limit access for a demo and remove unused resources when the demo ends, preserving required data first.

## One-time prerequisites

1. Confirm the project, linked billing account, eligible credit balance, expiry and monthly budget in Google Cloud Console. Do not reuse the old project or any original In Health infrastructure.
2. Install/login to the official Google Cloud CLI and Firebase CLI. The deployment machine also needs Flutter 3.47.6, Git, curl and Python 3. Cloud Shell supplies gcloud, but Flutter may need installation there.
3. Enable Cloud Run, Cloud Build, Artifact Registry, Secret Manager, Cloud SQL Admin and Firebase APIs. Add Firebase to this existing project without enabling Analytics unless requested.
4. Create an Artifact Registry Docker repository named `fittribe` in the selected region.
5. Create a runtime service account named `fittribe-api`. Grant it Cloud SQL Client at project scope and Secret Manager Secret Accessor **only on the five named secrets**. The deploying account needs the service-account-user permission plus build, Run, registry and Hosting deployment permissions. Do not create downloadable service-account keys.
6. Create the PostgreSQL instance and a separate database/user for FitTribe. Enable automatic backups and point-in-time recovery supported by the chosen edition. Retain at least seven daily backups, enable deletion protection, and test restoration to a separate instance before accepting real users. Leave public authorized networks empty; use the Cloud SQL integration socket from Cloud Run.
7. Create these Secret Manager secrets with fresh production values (never copy local secrets):

   | Secret | Value |
   | --- | --- |
   | `fittribe-database-url` | PostgreSQL connection URL with the Cloud SQL Unix socket |
   | `fittribe-user-signing-key` | Independent random key, at least 32 bytes |
   | `fittribe-admin-signing-key` | Different independent random key, at least 32 bytes |
   | `fittribe-admin-password-hash` | Argon2id PHC hash produced by `make -C backend hash` |
   | `fittribe-media-signing-key` | Third independent random key; retained for configuration compatibility |

   Database URL shape: `postgres://fittribe:PERCENT_ENCODED_PASSWORD@localhost/fittribe?host=/cloudsql/PROJECT:REGION:INSTANCE&sslmode=disable`. The Cloud SQL connector handles the encrypted connection; `sslmode=disable` applies to the local socket. Store the value through Secret Manager, not shell history, Git, chat or a public environment file.
8. Create two globally unique Hosting sites. Suggested IDs are in `.env.example`; availability must be checked. The user and admin origins must stay distinct.
9. Copy `.env.example` to `.env` in this directory and set actual resource names and immutable secret versions. This file is ignored. The example contains no credentials.
10. Update `frontend/assets/legal/privacy.json` with actual hosting providers and verified backup/log retention, then regenerate public pages with `python3 frontend/scripts/build-legal-pages.py`. The local-development wording must not be published unchanged.

The preparatory resources above require cloud permissions and active billing; the scripts intentionally do not silently choose a billing account, grant broad IAM roles or create a database tier.

## Release

From the repository root, after prerequisites and review:

```sh
make frontend-check
make backend-check
python3 scripts/check-catalog.py
./deploy/gcp/preflight.sh
# Commit the reviewed source, including deployment-specific policy wording.
./deploy/gcp/deploy-api.sh
./deploy/gcp/deploy-web.sh
```

`preflight.sh` is read-only and checks configured resources and secret metadata without reading secret values. `deploy-api.sh` requires a clean committed checkout, builds a Linux container in Cloud Build, runs the migration/catalog job, deploys the API, and checks database readiness. `deploy-web.sh` builds explicit production HTTPS URLs and publishes both Hosting targets. Public API invocation is required for the app's own authentication; private application routes still require the correct user/admin token.

No continuous deployment is enabled. GitHub Actions checks source and assets without cloud credentials.

## Verify and operate

- Check `/api/v1/health/ready`, user and administrator HTTPS sites, and all 45 illustrations.
- Create a disposable account; record a habit and a workout; sign in again and verify history/progress; save a weekly summary; delete the disposable account.
- Confirm user credentials cannot access administrator endpoints and that `/api/v1/peer-connections` returns 404 in MVP mode.
- Confirm a user-origin browser cannot call administrator APIs, even with an administrator token.
- Review Cloud Run logs without recording authentication tokens/passwords. Keep secrets out of browser build definitions.
- Keep preview-expiry behavior explicit: previews become inaccessible after 24 hours. The local cleanup worker also removes expired payloads; this initial Cloud Run deployment does not run a continuous worker, so expired payloads remain in the database until maintenance or account deletion. Add scheduled maintenance before a sustained public launch.
- Browser drafts are memory-only; reminders work only while the page is open. Phone ownership is not verified by SMS. These are intentional MVP limits.

For rollback, redirect Cloud Run traffic to the preceding known-good revision and roll back both Firebase Hosting releases. Migration 003 only adds a nullable illustration key and is compatible with the previous API; do not drop the column or delete workouts during an application rollback. Back up before future schema changes. Database recovery uses a tested Cloud SQL backup/PITR restore to a separate instance, verification, then a new pinned database secret version.

## Official references

- [Cloud Run containers and ports](https://docs.cloud.google.com/run/docs/configuring/services/containers)
- [Cloud Run secrets and pinned versions](https://docs.cloud.google.com/run/docs/configuring/services/secrets)
- [Cloud Run connection to Cloud SQL PostgreSQL](https://docs.cloud.google.com/sql/docs/postgres/connect-run)
- [Cloud Run job deployment flags](https://docs.cloud.google.com/sdk/gcloud/reference/run/jobs/deploy)
- [Firebase Hosting multiple sites and targets](https://firebase.google.com/docs/hosting/multisites)
