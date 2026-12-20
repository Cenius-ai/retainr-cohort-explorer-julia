#!/usr/bin/env bash
# Stop any Retainr server started from this checkout (used by local dev + CI).
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

me=$$
for pid in /proc/[0-9]*; do
  p="${pid#/proc/}"
  [ "$p" = "$me" ] && continue
  [ "$p" = "$PPID" ] && continue
  cmd=$(tr '\0' ' ' < "$pid/cmdline" 2>/dev/null) || continue
  case "$cmd" in
    julia*app.jl*) echo "stopping $p"; kill -9 "$p" 2>/dev/null ;;
  esac
done
exit 0
