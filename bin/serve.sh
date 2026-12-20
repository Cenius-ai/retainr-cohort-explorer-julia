#!/usr/bin/env bash
#
# Start Retainr Cohort Explorer in the foreground.
#
#   bash bin/serve.sh
#
# Binds 0.0.0.0 on $PORT (default 8000). Creates the schema and seeds the demo
# workspace on the way up, so a fresh clone is never a blank app.
set -euo pipefail
cd "$(dirname "$0")/.."

JULIA_BIN="${JULIA_BIN:-julia}"
export PORT="${PORT:-8000}"
export HOST="${HOST:-0.0.0.0}"

exec "$JULIA_BIN" --project=. app.jl
