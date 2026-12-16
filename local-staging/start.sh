#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
unset COMPOSE_FILE COMPOSE_PROJECT_NAME
[[ "${DOCKER_HOST:-unix://}" == unix://* ]]
[[ $(docker context inspect --format '{{.Endpoints.docker.Host}}') == unix://* ]]
docker compose -f compose.yaml up -d --build
for i in {1..30}; do
  if curl --noproxy '*' -sf --max-time 3 http://127.0.0.1:18761/health | grep -q 'local-synthetic'; then
    echo "FLEET http://127.0.0.1:18761/   TAXI http://127.0.0.1:18761/taxi"
    exit 0
  fi
  sleep 1
done
echo 'Local staging unavailable. Inspect docker compose logs.' >&2
exit 1
