#!/usr/bin/env bash
set -Eeuo pipefail
repository=$(git rev-parse --show-toplevel)
image=${UAT_OPERATOR_TEST_IMAGE:-pharmnote-uat-operator:test}
container=""
# shellcheck disable=SC2329 # Invoked by EXIT.
cleanup() {
  if [[ -n "$container" ]]; then docker stop "$container" >/dev/null; fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM
docker build --file "$repository/scripts/uat/Dockerfile" --tag "$image" "$repository"
# No host ports: synthetic PostgreSQL lives only in this disposable container's network namespace.
container=$(docker run --rm --detach --env POSTGRES_USER=fixture_admin --env POSTGRES_PASSWORD=local-synthetic-only --env POSTGRES_DB=postgres postgres:18.3-alpine)
for _attempt in $(seq 1 30); do
  if docker exec "$container" pg_isready -U fixture_admin -d postgres >/dev/null; then break; fi
  sleep 1
done
docker exec "$container" pg_isready -U fixture_admin -d postgres >/dev/null
docker exec "$container" psql -U fixture_admin -d postgres -v ON_ERROR_STOP=1 \
  -c "CREATE ROLE pharmnote_app LOGIN CREATEDB CREATEROLE NOSUPERUSER NOBYPASSRLS PASSWORD 'local-synthetic-only'" \
  -c 'CREATE DATABASE pharmnote OWNER pharmnote_app'
docker run --rm --network "container:$container" --read-only --tmpfs /tmp:rw,noexec,nosuid,size=128m \
  --env PGHOST=127.0.0.1 --env PGPORT=5432 --env PGSSLMODE=disable \
  --mount "type=bind,src=$repository/scripts/uat/tests,dst=/opt/uat/tests,readonly" \
  --entrypoint python "$image" /opt/uat/tests/integration_clone.py
