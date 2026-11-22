#!/usr/bin/env bash
set -euo pipefail

postgres_user="${POSTGRES_USER:-taskflow_user}"
postgres_db="${POSTGRES_DB:-taskflow}"
marker="persistence-$(date +%s)"

docker compose exec -T postgres \
  psql -U "$postgres_user" -d "$postgres_db" -v ON_ERROR_STOP=1 \
  -c "CREATE TABLE IF NOT EXISTS persistence_check (id serial PRIMARY KEY, marker text NOT NULL);"
docker compose exec -T postgres \
  psql -U "$postgres_user" -d "$postgres_db" -v ON_ERROR_STOP=1 \
  -c "TRUNCATE persistence_check; INSERT INTO persistence_check (marker) VALUES ('$marker');"

docker compose stop postgres
docker compose rm -f postgres
docker compose up -d postgres

for attempt in $(seq 1 30); do
  if docker compose exec -T postgres pg_isready -U "$postgres_user" -d "$postgres_db" >/dev/null 2>&1; then
    break
  fi
  if [[ "$attempt" -eq 30 ]]; then
    echo "PostgreSQL did not become ready after recreation"
    docker compose logs postgres
    exit 1
  fi
  sleep 2
done

stored_marker="$(
  docker compose exec -T postgres \
    psql -U "$postgres_user" -d "$postgres_db" -tAc \
    "SELECT marker FROM persistence_check LIMIT 1;"
)"

if [[ "$stored_marker" != "$marker" ]]; then
  echo "PostgreSQL persistence check failed"
  exit 1
fi

docker compose exec -T postgres \
  psql -U "$postgres_user" -d "$postgres_db" -v ON_ERROR_STOP=1 \
  -c "DROP TABLE persistence_check;"

echo "PostgreSQL data persisted across container recreation"
