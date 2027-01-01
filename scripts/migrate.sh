#!/usr/bin/env bash
# Runs every migration once, in order, on an EMPTY database.
set -euo pipefail
: "${ADMIN_URL:?set ADMIN_URL to the database owner connection string}"
for f in db/migrations/*.sql; do
  echo "applying $f"
  psql "$ADMIN_URL" -v ON_ERROR_STOP=1 --single-transaction -q -f "$f"
done
