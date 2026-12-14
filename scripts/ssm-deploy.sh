#!/usr/bin/env bash
# Deploy the image in IMAGE to the running staging instance, then check /health from outside.
set -euo pipefail

: "${AWS_REGION:?AWS_REGION is required}"
: "${DEPLOY_ENVIRONMENT:?DEPLOY_ENVIRONMENT is required}"
: "${IMAGE:?IMAGE is required}"
: "${LOG_GROUP:?LOG_GROUP is required}"

instances=$(aws ec2 describe-instances \
  --region "$AWS_REGION" \
  --filters \
  "Name=tag:Project,Values=beacon" \
  "Name=tag:Environment,Values=${DEPLOY_ENVIRONMENT}" \
  "Name=instance-state-name,Values=running" \
  --query 'Reservations[].Instances[].{Id:InstanceId,Ip:PublicIpAddress}' \
  --output json)

count=$(jq 'length' <<<"$instances")
if [[ "$count" != "1" ]]; then
  echo "Expected one running beacon ${DEPLOY_ENVIRONMENT} instance, found ${count}."
  echo "Apply terraform for that environment, then re-run this job."
  exit 1
fi

instance_id=$(jq -r '.[0].Id' <<<"$instances")
public_ip=$(jq -r '.[0].Ip' <<<"$instances")
if [[ -z "$public_ip" || "$public_ip" == "null" ]]; then
  echo "Instance ${instance_id} has no public IP."
  exit 1
fi
echo "instance=${instance_id} ip=${public_ip}"

echo "Waiting for the SSM agent"
online=0
for _ in $(seq 1 36); do
  ping_status=$(aws ssm describe-instance-information \
    --region "$AWS_REGION" \
    --filters "Key=InstanceIds,Values=${instance_id}" \
    --query 'InstanceInformationList[0].PingStatus' \
    --output text)
  if [[ "$ping_status" == "Online" ]]; then
    online=1
    break
  fi
  sleep 10
done
if [[ "$online" != "1" ]]; then
  echo "Instance ${instance_id} is running, but the SSM agent is not online."
  exit 1
fi

send_script() {
  local rollback_flag=$1
  local target_image=$2
  local command_body
  command_body=$(jq -nr \
    --arg image "$target_image" \
    --arg region "$AWS_REGION" \
    --arg log_group "$LOG_GROUP" \
    --arg rollback "$rollback_flag" \
    --rawfile script scripts/deploy-beacon.sh \
    '"export IMAGE=\($image | @sh)\nexport AWS_REGION=\($region | @sh)\nexport LOG_GROUP=\($log_group | @sh)\nexport ROLLBACK=\($rollback | @sh)\nbash -s <<'\''BEACON_DEPLOY_SCRIPT'\''\n\($script)\nBEACON_DEPLOY_SCRIPT"')

  local command_id status stdout stderr
  command_id=$(aws ssm send-command \
    --region "$AWS_REGION" \
    --instance-ids "$instance_id" \
    --document-name AWS-RunShellScript \
    --comment "beacon ${rollback_flag} ${target_image}" \
    --timeout-seconds 300 \
    --parameters "$(jq -n --arg body "$command_body" '{commands: [$body]}')" \
    --query Command.CommandId \
    --output text)
  echo "command=${command_id}"

  status="Pending"
  for _ in $(seq 1 60); do
    if status=$(aws ssm get-command-invocation \
      --region "$AWS_REGION" \
      --command-id "$command_id" \
      --instance-id "$instance_id" \
      --query Status \
      --output text 2>/dev/null); then
      case "$status" in
        Success | Failed | Cancelled | TimedOut) break ;;
      esac
    else
      status="Pending"
    fi
    sleep 5
  done

  stdout=$(aws ssm get-command-invocation \
    --region "$AWS_REGION" \
    --command-id "$command_id" \
    --instance-id "$instance_id" \
    --query StandardOutputContent \
    --output text 2>/dev/null || true)
  stderr=$(aws ssm get-command-invocation \
    --region "$AWS_REGION" \
    --command-id "$command_id" \
    --instance-id "$instance_id" \
    --query StandardErrorContent \
    --output text 2>/dev/null || true)
  printf 'status=%s\n%s\n%s\n' "$status" "$stdout" "$stderr"
  if [[ "$status" != "Success" ]]; then
    return 1
  fi
}

echo "Deploying ${IMAGE}"
if ! deploy_output=$(send_script 0 "$IMAGE"); then
  printf '%s\n' "$deploy_output"
  exit 1
fi
printf '%s\n' "$deploy_output"
previous=$(printf '%s\n' "$deploy_output" | awk -F= '/^previous=/ { print substr($0, index($0, "=") + 1); exit }')

echo "Checking http://${public_ip}:8080/health"
healthy=0
for _ in 1 2 3 4 5 6 7 8 9 10; do
  if curl -fsS "http://${public_ip}:8080/health"; then
    echo
    healthy=1
    break
  fi
  sleep 3
done

if [[ "$healthy" == "1" ]]; then
  echo "deploy=ok"
  exit 0
fi

echo "Public health check failed."
if [[ -z "$previous" || "$previous" == "$IMAGE" ]]; then
  echo "No previous image to restore."
  exit 1
fi

echo "Restoring ${previous}"
send_script 1 "$previous"
exit 1
