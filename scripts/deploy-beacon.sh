#!/usr/bin/env bash
# Replace the beacon container, check /health, and restore the previous image on failure.
# Runs on the EC2 instance through SSM. The runner sets IMAGE, AWS_REGION, and LOG_GROUP.
set -euo pipefail

image=${IMAGE:?IMAGE is required}
region=${AWS_REGION:?AWS_REGION is required}
log_group=${LOG_GROUP:?LOG_GROUP is required}
rollback=${ROLLBACK:-0}

previous=""
if docker inspect beacon >/dev/null 2>&1; then
  previous=$(docker inspect -f '{{.Config.Image}}' beacon)
fi
echo "previous=${previous}"

run_container() {
  local target=$1
  docker pull "$target"
  docker rm -f beacon >/dev/null 2>&1 || true
  docker run -d \
    --name beacon \
    --restart unless-stopped \
    --publish 8080:8080 \
    --log-driver awslogs \
    --log-opt "awslogs-region=${region}" \
    --log-opt "awslogs-group=${log_group}" \
    --log-opt awslogs-stream=beacon \
    "$target"
}

wait_for_health() {
  local attempt
  for attempt in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    if curl -fsS http://127.0.0.1:8080/health >/dev/null; then
      echo "local health ok on attempt ${attempt}"
      return 0
    fi
    sleep 3
  done
  echo "local health failed"
  return 1
}

restore_previous() {
  if [[ -z "$previous" || "$previous" == "$image" ]]; then
    echo "rollback=skipped"
    return
  fi
  echo "rolling back to ${previous}"
  if run_container "$previous" && wait_for_health; then
    echo "rollback=ok"
  else
    echo "rollback=failed"
  fi
}

if [[ "$rollback" == "1" ]]; then
  run_container "$image"
  wait_for_health
  exit
fi

if ! run_container "$image"; then
  echo "smoke=failed"
  restore_previous
  exit 1
fi

if ! wait_for_health; then
  echo "smoke=failed"
  restore_previous
  exit 1
fi

echo "smoke=ok"
