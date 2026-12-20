#!/usr/bin/env julia
#
# Retainr Cohort Explorer — server entrypoint.
#
#   julia --project=. app.jl
#
# Binds 0.0.0.0 on $PORT (default 8000), creates the SQLite schema, seeds the demo
# workspace when it is empty, and serves the app in the foreground.
using Retainr

Retainr.Server.boot()
