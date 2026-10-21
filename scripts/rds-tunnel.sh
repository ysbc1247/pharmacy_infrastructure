#!/usr/bin/env bash

set -euo pipefail

readonly DEFAULT_PROFILE="theokim-personal"
readonly DEFAULT_REGION="ap-northeast-2"
readonly DEFAULT_LOCAL_PORT="35432"
readonly DEFAULT_CLUSTER="pharmnote-prototype"
readonly DEFAULT_SERVICE="backend"
readonly DEFAULT_CONTAINER="rds-tunnel"
readonly DEFAULT_DB_IDENTIFIER="pharmnote-prototype-postgres"
readonly DEFAULT_SECRET_ID="pharmnote-prototype/backend"
readonly DEFAULT_KEEPALIVE_SECONDS="600"

mode="start"
aws_profile="${AWS_PROFILE:-$DEFAULT_PROFILE}"
aws_region="${AWS_REGION:-$DEFAULT_REGION}"
local_port="${PHARMNOTE_RDS_LOCAL_PORT:-$DEFAULT_LOCAL_PORT}"
cluster_name="$DEFAULT_CLUSTER"
service_name="$DEFAULT_SERVICE"
container_name="$DEFAULT_CONTAINER"
db_identifier="$DEFAULT_DB_IDENTIFIER"
secret_id="$DEFAULT_SECRET_ID"
start_service=false
refresh_task=false
restore_desired_count=false
original_desired_count=""
keepalive_seconds="${PHARMNOTE_RDS_KEEPALIVE_SECONDS:-$DEFAULT_KEEPALIVE_SECONDS}"
keepalive_pid=""

usage() {
  cat <<'EOF'
Usage: ./scripts/rds-tunnel.sh [start|check|password] [options]

Commands:
  start       Open the private RDS tunnel in the foreground (default).
  check       Verify AWS identity, RDS metadata, secret access, and ECS Exec readiness.
  password    Copy the database password from Secrets Manager to the macOS clipboard.

Options:
  --profile NAME       AWS CLI profile (default: AWS_PROFILE or theokim-personal).
  --region REGION      AWS region (default: AWS_REGION or ap-northeast-2).
  --local-port PORT    Loopback port (default: PHARMNOTE_RDS_LOCAL_PORT or 35432).
  --start-service      Start one backend task when desired count is zero; restore it on exit.
  --refresh-task       Force a new deployment when no running task has ECS Exec enabled.
  -h, --help           Show this help.

The password is never printed. Use the password command to place it on the clipboard.
EOF
}

die() {
  printf 'Error: %s\n' "$*" >&2
  exit 1
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || die "Required command not found: $1"
}

aws_cmd() {
  aws --profile "$aws_profile" --region "$aws_region" "$@"
}

cleanup() {
  if [[ -n "$keepalive_pid" ]]; then
    kill "$keepalive_pid" >/dev/null 2>&1 || true
    wait "$keepalive_pid" 2>/dev/null || true
    keepalive_pid=""
  fi
  if [[ "$restore_desired_count" == true ]]; then
    printf '\nRestoring ECS service desired count to %s...\n' "$original_desired_count" >&2
    aws_cmd ecs update-service \
      --cluster "$cluster_name" \
      --service "$service_name" \
      --desired-count "$original_desired_count" \
      --output json >/dev/null || printf 'Warning: ECS desired count restoration failed.\n' >&2
  fi
}

trap cleanup EXIT

start_keepalive() {
  (
    while sleep "$keepalive_seconds"; do
      nc -z 127.0.0.1 "$local_port" >/dev/null 2>&1 || true
    done
  ) &
  keepalive_pid="$!"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    start|check|password)
      mode="$1"
      shift
      ;;
    --profile)
      [[ $# -ge 2 ]] || die "--profile requires a value"
      aws_profile="$2"
      shift 2
      ;;
    --region)
      [[ $# -ge 2 ]] || die "--region requires a value"
      aws_region="$2"
      shift 2
      ;;
    --local-port)
      [[ $# -ge 2 ]] || die "--local-port requires a value"
      local_port="$2"
      shift 2
      ;;
    --start-service)
      start_service=true
      shift
      ;;
    --refresh-task)
      refresh_task=true
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "Unknown argument: $1"
      ;;
  esac
done

[[ "$local_port" =~ ^[0-9]+$ ]] || die "Local port must be numeric: $local_port"
((local_port >= 1024 && local_port <= 65535)) || die "Local port must be between 1024 and 65535"
[[ "$keepalive_seconds" =~ ^([1-9][0-9]*([.][0-9]+)?|0[.][0-9]*[1-9][0-9]*)$ ]] \
  || die "Keepalive interval must be a positive number"

require_command aws
require_command jq

account_id="$(aws_cmd sts get-caller-identity --query Account --output text)"
[[ -n "$account_id" && "$account_id" != "None" ]] || die "Unable to resolve AWS account for profile $aws_profile"

db_details="$(aws_cmd rds describe-db-instances \
  --db-instance-identifier "$db_identifier" \
  --query 'DBInstances[0].[Endpoint.Address,Endpoint.Port,DBName,MasterUsername,PubliclyAccessible,DBInstanceStatus]' \
  --output text)"
IFS=$'\t' read -r db_endpoint db_port db_name db_master_username publicly_accessible db_status <<<"$db_details"

[[ "$db_status" == "available" ]] || die "RDS instance $db_identifier is not available (status: $db_status)"
case "$publicly_accessible" in
  False|false) ;;
  *) die "RDS instance unexpectedly reports PubliclyAccessible=$publicly_accessible" ;;
esac

secret_payload="$(aws_cmd secretsmanager get-secret-value \
  --secret-id "$secret_id" \
  --query SecretString \
  --output text)"
db_username="$(jq -er '.DB_USERNAME | select(type == "string" and length > 0)' <<<"$secret_payload")"
jq -e '.DB_PASSWORD | type == "string" and length > 0' <<<"$secret_payload" >/dev/null \
  || die "DB_PASSWORD is missing from Secrets Manager secret $secret_id"
[[ "$db_username" == "$db_master_username" ]] \
  || die "RDS master username and Secrets Manager DB_USERNAME do not match"

printf 'AWS profile:     %s\n' "$aws_profile"
printf 'AWS account:     %s\n' "$account_id"
printf 'AWS region:      %s\n' "$aws_region"
printf 'RDS identifier:  %s\n' "$db_identifier"
printf 'RDS visibility:  private\n'
printf 'Local host:      127.0.0.1\n'
printf 'Local port:      %s\n' "$local_port"
printf 'Database:        %s\n' "$db_name"
printf 'Username:        %s\n' "$db_username"
printf 'Password source: AWS Secrets Manager %s (not printed)\n' "$secret_id"
printf 'SSL mode:        require\n'

if [[ "$mode" == "password" ]]; then
  require_command pbcopy
  jq -er '.DB_PASSWORD' <<<"$secret_payload" | tr -d '\n' | pbcopy
  unset secret_payload
  printf 'Database password copied to the macOS clipboard.\n'
  exit 0
fi

unset secret_payload

service_details="$(aws_cmd ecs describe-services \
  --cluster "$cluster_name" \
  --services "$service_name" \
  --query 'services[0].[enableExecuteCommand,desiredCount,runningCount,status]' \
  --output text)"
IFS=$'\t' read -r execute_command_enabled desired_count running_count service_status <<<"$service_details"

[[ "$service_status" == "ACTIVE" ]] || die "ECS service $service_name is not active"
case "$execute_command_enabled" in
  True|true) ;;
  *) die "ECS Exec is disabled on $cluster_name/$service_name. Apply the merged infrastructure change first." ;;
esac

if ((desired_count == 0)); then
  [[ "$start_service" == true ]] \
    || die "ECS service desired count is zero. Re-run with --start-service to start one task temporarily."
  original_desired_count="$desired_count"
  restore_desired_count=true
  printf 'Starting one ECS backend task for the tunnel...\n'
  aws_cmd ecs update-service \
    --cluster "$cluster_name" \
    --service "$service_name" \
    --desired-count 1 \
    --output json >/dev/null
  aws_cmd ecs wait services-stable --cluster "$cluster_name" --services "$service_name"
elif ((running_count == 0)); then
  printf 'Waiting for the configured ECS task to become stable...\n'
  aws_cmd ecs wait services-stable --cluster "$cluster_name" --services "$service_name"
fi

find_exec_task() {
  local task_arns=()
  local task_info

  while IFS= read -r task_arn; do
    [[ -n "$task_arn" ]] && task_arns+=("$task_arn")
  done < <(aws_cmd ecs list-tasks \
    --cluster "$cluster_name" \
    --service-name "$service_name" \
    --desired-status RUNNING \
    --output json | jq -r '.taskArns[]')

  ((${#task_arns[@]} > 0)) || return 1

  task_info="$(aws_cmd ecs describe-tasks \
    --cluster "$cluster_name" \
    --tasks "${task_arns[@]}" \
    --output json | jq -er --arg container "$container_name" '
      [
        .tasks[]
        | select(.lastStatus == "RUNNING" and .enableExecuteCommand == true)
        | . as $task
        | .containers[]
        | select(.name == $container)
        | select(any(.managedAgents[]?; .name == "ExecuteCommandAgent" and .lastStatus == "RUNNING"))
        | {
            task_id: ($task.taskArn | split("/") | last),
            runtime_id: .runtimeId
          }
        | select(.runtime_id != null and .runtime_id != "")
      ][0]
      | select(. != null)
      | [.task_id, .runtime_id]
      | @tsv
    ')" || return 1

  printf '%s\n' "$task_info"
}

if ! exec_task_details="$(find_exec_task)"; then
  [[ "$refresh_task" == true ]] \
    || die "No running RDS tunnel sidecar has a ready ECS Exec agent. Re-run with --refresh-task to replace the task."
  printf 'Replacing the service task so the tunnel sidecar inherits ECS Exec...\n'
  aws_cmd ecs update-service \
    --cluster "$cluster_name" \
    --service "$service_name" \
    --force-new-deployment \
    --output json >/dev/null
  aws_cmd ecs wait services-stable --cluster "$cluster_name" --services "$service_name"
  exec_task_details="$(find_exec_task)" \
    || die "The replacement task is running but the RDS tunnel sidecar agent is still unavailable"
fi

IFS=$'\t' read -r task_id runtime_id <<<"$exec_task_details"
[[ -n "$task_id" && -n "$runtime_id" ]] \
  || die "ECS task selection returned an incomplete Session Manager target"
printf 'ECS task:        %s\n' "$task_id"

if [[ "$mode" == "check" ]]; then
  printf 'Tunnel prerequisites are ready.\n'
  exit 0
fi

require_command session-manager-plugin
require_command lsof
require_command nc
if lsof -nP -iTCP:"$local_port" -sTCP:LISTEN >/dev/null 2>&1; then
  die "Local TCP port $local_port is already in use"
fi

session_target="ecs:${cluster_name}_${task_id}_${runtime_id}"
session_parameters="$(jq -nc \
  --arg host "$db_endpoint" \
  --arg port "$db_port" \
  --arg local_port "$local_port" \
  '{host:[$host],portNumber:[$port],localPortNumber:[$local_port]}')"

printf '\nTunnel opening. Keep this terminal running and press Ctrl-C to close it.\n'
printf 'PostgreSQL URL: postgresql://%s@127.0.0.1:%s/%s?sslmode=require\n' \
  "$db_username" "$local_port" "$db_name"
printf 'JDBC URL:       jdbc:postgresql://127.0.0.1:%s/%s?sslmode=require\n\n' \
  "$local_port" "$db_name"
printf 'Session window: up to 6 hours; local keepalive probe every 10 minutes.\n\n'

start_keepalive
aws_cmd ssm start-session \
  --target "$session_target" \
  --document-name AWS-StartPortForwardingSessionToRemoteHost \
  --parameters "$session_parameters"
