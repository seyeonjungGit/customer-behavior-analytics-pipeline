#!/bin/bash
set -e

cd "$(dirname "$0")/.."

set -a
source docker/.env
set +a

CONTAINER="superset-light"

docker exec -it "$CONTAINER" superset db upgrade
docker exec -it "$CONTAINER" superset fab create-admin \
  --username "${SUPERSET_ADMIN_USER:-admin}" \
  --password "${SUPERSET_ADMIN_PASSWORD:-admin}" \
  --firstname Admin --lastname User --email admin@example.com
docker exec -it "$CONTAINER" superset init
docker restart "$CONTAINER"
