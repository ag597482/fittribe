# Proposed Google Cloud deployment

Target project from the owner's latest screenshot: `gdp-event-ay3u3u`.

Planned services: Firebase Hosting for separate user/admin sites, Cloud Run for the Go API, Cloud SQL PostgreSQL for persistent data, Secret Manager and Artifact Registry.

Deployment is step 9. No cloud resources, credentials, Firebase bindings, IAM changes or deploy automation are created in step 1. Before provisioning, verify the active account/project, credits and expiry, eligible services, permissions, regional availability and a monthly cost estimate.

Do not use the older `gdp-event-gqyoy7` project or the original In Health Firebase/Railway deployment. Do not deploy the root Makefile's localhost web build. Production needs explicit HTTPS URLs, origin allowlists, backups and tested recovery.
