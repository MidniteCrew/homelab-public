#!/usr/bin/env bash
# Deploy script. Self-hosted runners trigger this
set -euo pipefail
cd "$(dirname "$0")/.."

SERVICE=myap # container name
HEALTH_TIMEOUT=60 # seconds

# Step 1: backup
echo "== backup first"
if [ -x ./fakepath ]; then ./fakepath; else echo "(no backup script, skipping)"; fi

# Step 2: pull
echo "== pull"
before=$(git rev-parse --short HEAD)
git pull --ff-only # stop if history diverged
after=$(git rev-parse --short HEAD)
if [ "$before" = "$after" ]; then
  echo "already up to date ($after)"
else
  git log --oneline "$before..$after"
fi

# Step 3: rebuild
echo "== build + restart"
docker compose up -d --build "$SERVICE"

# Step 4: wait for the healthcheck, fail the job if it never goes healthy
echo "== waiting for health"
for _ in $(seq 1 $((HEALTH_TIMEOUT / 2))); do
  status=$(docker inspect --format '{{.State.Health.Status}}' "$SERVICE" 2>/dev/null || echo unknown)
  if [ "$status" = healthy ]; then
    echo "healthy, running $after"
    exit 0
  fi
  sleep 2
done

echo "NOT healthy after ${HEALTH_TIMEOUT}s. Logs:"
docker compose logs --tail 30 "$SERVICE"
exit 1
