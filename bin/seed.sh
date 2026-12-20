#!/usr/bin/env bash
#
# Seed the demo workspace (thin wrapper around bin/seed.jl).
#
#   bash bin/seed.sh
#
# Creates the SQLite schema if needed and inserts the demo accounts and sample
# cohorts. Idempotent — re-running it changes nothing. Never starts the server.
set -euo pipefail
cd "$(dirname "$0")/.."

exec "${JULIA_BIN:-julia}" --project=. bin/seed.jl
