#!/usr/bin/env bash
# Usage: RESTORE_URL=... scripts/restore.sh backups/file.dump   (target must be an EMPTY database)
# On a brand new server, first create the campus_api role (see 003_security.sql).
set -euo pipefail
: "${RESTORE_URL:?}"
pg_restore --exit-on-error -d "$RESTORE_URL" "$1"
psql "$RESTORE_URL" -c "SELECT count(*) AS reconciliation_errors FROM reconciliation_errors"
