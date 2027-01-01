#!/usr/bin/env bash
# Runs each unapplied migration once, in filename order, recording it in schema_migrations.
set -euo pipefail
: "${ADMIN_URL:?set ADMIN_URL to the database owner connection string}"

psql "$ADMIN_URL" -v ON_ERROR_STOP=1 -q <<'SQL'
CREATE TABLE IF NOT EXISTS schema_migrations (
    filename   text PRIMARY KEY,
    applied_at timestamptz NOT NULL DEFAULT now()
);
SQL

shopt -s nullglob
files=(db/migrations/*.sql)
if (( ${#files[@]} == 0 )); then
  echo "no migrations found in db/migrations/"
  exit 0
fi

mapfile -t sorted < <(LC_ALL=C printf '%s\n' "${files[@]}" | sort)

for f in "${sorted[@]}"; do
  name="$(basename "$f")"
  applied="$(psql "$ADMIN_URL" -v ON_ERROR_STOP=1 -q -tA -v fname="$name" \
    <<< "SELECT 1 FROM schema_migrations WHERE filename = :'fname';")"
  if [[ "$applied" == "1" ]]; then
    echo "skipping $name (already applied)"
    continue
  fi
  echo "applying $name"
  psql "$ADMIN_URL" -v ON_ERROR_STOP=1 --single-transaction -q -f "$f"
  psql "$ADMIN_URL" -v ON_ERROR_STOP=1 -q -v fname="$name" \
    <<< "INSERT INTO schema_migrations (filename) VALUES (:'fname');"
done
