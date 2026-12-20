"""
Runtime configuration for Retainr Cohort Explorer.

Every value has a working default so a fresh clone boots with no `.env` file.
"""
module AppConfig

const PROJECT_ROOT = normpath(joinpath(@__DIR__, ".."))

const APP_NAME = "Retainr Cohort Explorer"
const APP_TAGLINE = "Weekly cohort retention analysis, without the BI invoice."

"Absolute path to the SQLite database file (override with RETAINR_DB_PATH)."
db_path() = get(ENV, "RETAINR_DB_PATH", joinpath(PROJECT_ROOT, "data", "retainr.db"))

"HTTP port; the sandbox/proxy sets PORT."
port() = parse(Int, get(ENV, "PORT", "8000"))

"Bind address — 0.0.0.0 so the app is reachable from outside the process."
host() = get(ENV, "HOST", "0.0.0.0")

"Seed the demo workspace on boot when the database has no cohorts yet."
seed_on_boot() = lowercase(get(ENV, "RETAINR_SEED_ON_BOOT", "true")) != "false"

"Document root for static assets."
public_root() = joinpath(PROJECT_ROOT, "public")

"Directory holding the SQL schema and the sample CSV."
db_dir() = joinpath(PROJECT_ROOT, "db")

"""Standard demo account credentials (also used by the seed script)."""
module Demo
const EMAIL = "cenius@cenius.ai"
const USERNAME = "cenius"
const PASSWORD = "cenius"
end


"""
    load_dotenv!(path)

Load `KEY=value` pairs from a `.env` file into the process environment.
Real environment variables always win, and a missing file is not an error —
so the app boots identically with or without one.
"""
function load_dotenv!(path::AbstractString = joinpath(PROJECT_ROOT, ".env"))
    isfile(path) || return nothing
    for raw_line in eachline(path)
        line = strip(raw_line)
        (isempty(line) || startswith(line, "#")) && continue
        separator = findfirst('=', line)
        separator === nothing && continue
        key = strip(line[1:separator-1])
        value = strip(line[separator+1:end])
        isempty(key) && continue
        value = replace(value, r"^\"(.*)\"$" => s"\1")
        haskey(ENV, key) || (ENV[key] = value)
    end
    nothing
end

end
