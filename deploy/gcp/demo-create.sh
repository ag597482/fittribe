#!/usr/bin/env bash
# Run from the reviewed release in Cloud Shell. No local accounts are uploaded.
set -euo pipefail
project=gdp-event-ay3u3u
zone=asia-south1-a
name=fittribe-demo
revision=$(git rev-parse HEAD)
[[ -z "$(git status --porcelain)" ]] || { echo 'A clean committed checkout is required'; exit 1; }
deadline=$(date -u -d '+2 hours' '+%Y-%m-%dT%H:%M:%SZ')
# Dedicated network: only HTTP/HTTPS ingress. No SSH, database or API port exposure.
if ! gcloud compute networks describe "$name" --project "$project" >/dev/null 2>&1; then
  gcloud compute networks create "$name" --project "$project" --subnet-mode=custom
fi
if ! gcloud compute networks subnets describe "$name" --project "$project" --region asia-south1 >/dev/null 2>&1; then
  gcloud compute networks subnets create "$name" --project "$project" --network "$name" --region asia-south1 --range 10.91.0.0/24
fi
if ! gcloud compute firewall-rules describe fittribe-demo-web --project "$project" >/dev/null 2>&1; then
  gcloud compute firewall-rules create fittribe-demo-web --project "$project" --network "$name" \
    --allow tcp:80,tcp:443 --source-ranges 0.0.0.0/0 --target-tags fittribe-demo-web
fi
gcloud compute instances create "$name" --project "$project" --zone "$zone" \
  --machine-type=e2-medium --network "$name" --subnet "$name" --tags fittribe-demo-web \
  --image-family=debian-12 --image-project=debian-cloud --boot-disk-size=20GB --boot-disk-type=pd-standard --boot-disk-auto-delete \
  --no-service-account --no-scopes --no-restart-on-failure --maintenance-policy=MIGRATE \
  --termination-time="$deadline" --instance-termination-action=DELETE \
  --metadata="fittribe-revision=$revision,fittribe-deadline=$deadline,block-project-ssh-keys=true,serial-port-enable=false" \
  --metadata-from-file=startup-script=deploy/gcp/demo-startup.sh
gcloud compute instances describe "$name" --project "$project" --zone "$zone" \
  --format='yaml(name,status,scheduling.terminationTime,scheduling.instanceTerminationAction,disks.autoDelete,networkInterfaces.accessConfigs.natIP)'
echo "The demo and its database disk are scheduled for deletion at $deadline."
