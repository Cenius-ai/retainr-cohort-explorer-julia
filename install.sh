#!/usr/bin/env bash
#
# Retainr Cohort Explorer — one-shot setup.
#
# Installs the project's Julia dependencies, precompiles them, creates the SQLite
# schema and seeds the demo workspace. It installs nothing at the system level and
# it never starts the web server (run `bash bin/serve.sh` for that).
#
# Safe to re-run: every step is idempotent.
set -euo pipefail
cd "$(dirname "$0")"

JULIA_BIN="${JULIA_BIN:-julia}"

if ! command -v "$JULIA_BIN" >/dev/null 2>&1; then
  echo "error: julia not found on PATH. Install Julia 1.10+ (see INSTALL.md)." >&2
  exit 1
fi

echo "==> Julia version"
"$JULIA_BIN" --version

echo "==> Instantiating project dependencies (Project.toml + Manifest.toml)"
"$JULIA_BIN" --project=. -e 'using Pkg; Pkg.instantiate()'

echo "==> Precompiling (pays the compile cost once, at install time)"
"$JULIA_BIN" --project=. -e 'using Pkg; Pkg.precompile()'

echo "==> Creating the SQLite schema and seeding the demo workspace"
"$JULIA_BIN" --project=. bin/seed.jl

echo
echo "Setup complete."
echo "  Start the app : bash bin/serve.sh          (binds 0.0.0.0:\${PORT:-8000})"
echo "  Run the tests : julia --project=. -e 'using Pkg; Pkg.test()'"
echo "  Demo login    : cenius@cenius.ai / cenius"
