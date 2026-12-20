#!/usr/bin/env julia
#
# Retainr Cohort Explorer — seed entrypoint.
#
#   julia --project=. bin/seed.jl
#
# Creates the schema if needed and inserts the demo accounts plus sample cohorts.
# Idempotent: re-running it changes nothing. It never starts the HTTP server.
using Retainr

Retainr.AppConfig.load_dotenv!()
Retainr.Seed.seed!()
exit(0)
