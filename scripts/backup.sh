#!/usr/bin/env bash
set -euo pipefail
: "${ADMIN_URL:?}"
mkdir -p backups
out="backups/campusledger-$(date +%Y%m%d-%H%M%S).dump"
pg_dump "$ADMIN_URL" -Fc -f "$out"
echo "$out"
