#!/usr/bin/env bash

set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly TEST_DIR
REPOSITORY_ROOT="$(cd "$TEST_DIR/../.." && pwd)"
readonly REPOSITORY_ROOT
readonly FIXTURE_BIN="$TEST_DIR/fixtures"
readonly TUNNEL_SCRIPT="$REPOSITORY_ROOT/scripts/rds-tunnel.sh"

set +e
disabled_output="$(
  PATH="$FIXTURE_BIN:$PATH" \
    MOCK_TASK_AGENT_STATUS=STOPPED \
    "$TUNNEL_SCRIPT" check 2>&1
)"
disabled_status=$?
set -e

[[ "$disabled_status" -eq 1 ]] \
  || { printf 'Expected disabled task selection to fail, got %s\n' "$disabled_status" >&2; exit 1; }
[[ "$disabled_output" == *"No running RDS tunnel sidecar has a ready ECS Exec agent"* ]] \
  || { printf 'Missing disabled-task error:\n%s\n' "$disabled_output" >&2; exit 1; }

enabled_output="$(
  PATH="$FIXTURE_BIN:$PATH" \
    MOCK_TASK_AGENT_STATUS=RUNNING \
    "$TUNNEL_SCRIPT" check 2>&1
)"

[[ "$enabled_output" == *"ECS task:        mock-task-id"* ]] \
  || { printf 'Expected a complete ECS task target:\n%s\n' "$enabled_output" >&2; exit 1; }
[[ "$enabled_output" == *"Tunnel prerequisites are ready."* ]] \
  || { printf 'Missing ready result:\n%s\n' "$enabled_output" >&2; exit 1; }

printf 'RDS tunnel task-selection regression tests passed.\n'
