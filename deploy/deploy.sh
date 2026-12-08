#!/usr/bin/env bash
# Runs on the EC2 server as root, sent by the deploy workflow through SSM Run Command.
# Same steps as docs/runbook-manual-deploy.md, steps 6 and 7.
# Usage: deploy.sh IMAGE_URI
set -euo pipefail

IMAGE="$1"
REGISTRY="${IMAGE%%/*}"
REGION="us-east-1"
COMPOSE="docker compose -f docker-compose.prod.yml"
export HOME=/root   # SSM Run Command may not set HOME, and docker login needs it

cd /opt/toga

# Point .env at the new image. The secrets in .env stay as they are.
sed -i "s|^IMAGE=.*|IMAGE=${IMAGE}|" .env
grep -qx "IMAGE=${IMAGE}" .env

aws ecr get-login-password --region "$REGION" | docker login --username AWS --password-stdin "$REGISTRY"
$COMPOSE pull
$COMPOSE run --rm app python manage.py migrate --noinput   # migrate before the new app starts
$COMPOSE up -d
$COMPOSE exec -T nginx nginx -s reload                     # pick up any nginx.conf change
docker image prune -f                                      # keep the 20 GB disk from filling up

# Check from the server itself; the workflow checks again from the internet.
for i in $(seq 1 10); do
  if curl -fsS http://localhost/health/; then echo; echo "Deployed $IMAGE"; exit 0; fi
  sleep 3
done
echo "Health check failed on the server" >&2
$COMPOSE logs --tail 50 app >&2
exit 1
