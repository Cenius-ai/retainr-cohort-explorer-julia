"""
Embedded SQLite persistence: one lazily-created connection guarded by a lock,
schema bootstrap from `db/schema.sql`, and small parameterised query helpers.

Every statement in this application goes through these helpers so user input is
always bound, never interpolated.
"""
module DB

import SQLite, DBInterface
using Dates

using ..AppConfig

export rows, row, execute, insert, transaction, ensure_schema, handle, connect,
       set_handle!, close_handle!, now_iso

const LOCK = ReentrantLock()
const HANDLE = Ref{Union{SQLite.DB,Nothing}}(nothing)

"UTC timestamp in ISO-8601, the storage format for every timestamp column."
now_iso() = string(Dates.now(Dates.UTC))

function connect(path::AbstractString = AppConfig.db_path())
    # Relative paths resolve against the project root so the app opens the same
    # file no matter which directory it was launched from.
    resolved = if path == ":memory:" || isabspath(path)
        path
    else
        joinpath(AppConfig.PROJECT_ROOT, path)
    end
    resolved == ":memory:" || mkpath(dirname(resolved))
    database = SQLite.DB(resolved)
    DBInterface.execute(database, "PRAGMA foreign_keys = ON")
    DBInterface.execute(database, "PRAGMA busy_timeout = 5000")
    database
end

"Return the process-wide connection, opening it on first use."
function handle()
    database = HANDLE[]
    if database === nothing
        database = connect()
        HANDLE[] = database
    end
    database
end

"Point the process at an already-open connection (used by the test suite)."
function set_handle!(database)
    close_handle!()
    HANDLE[] = database
    database
end

function close_handle!()
    database = HANDLE[]
    HANDLE[] = nothing
    database === nothing || SQLite.close(database)
    nothing
end

"""
    rows(sql, params)

Run a query and return every row as a `Dict{Symbol,Any}`. Materialised inside
the lock so callers never hold a live statement.
"""
function rows(sql::AbstractString, params = ())
    lock(LOCK) do
        collected = Dict{Symbol,Any}[]
        for result_row in DBInterface.execute(handle(), sql, params)
            record = Dict{Symbol,Any}()
            for (key, value) in pairs(result_row)
                record[key] = value
            end
            push!(collected, record)
        end
        collected
    end
end

"Run a query returning at most one row (or `nothing`)."
function row(sql::AbstractString, params = ())
    result = rows(sql, params)
    isempty(result) ? nothing : result[1]
end

"Run a write statement; returns the number of affected rows."
function execute(sql::AbstractString, params = ())
    lock(LOCK) do
        database = handle()
        DBInterface.execute(database, sql, params)
        count_row = first(DBInterface.execute(database, "SELECT changes() AS n"))
        Int(count_row[:n])
    end
end

"Run an INSERT and return the generated row id."
function insert(sql::AbstractString, params = ())
    lock(LOCK) do
        database = handle()
        DBInterface.execute(database, sql, params)
        Int(SQLite.last_insert_rowid(database))
    end
end

"""
    transaction(f)

Run `f(db)` inside a single SQLite transaction; rolls back on any exception.
"""
function transaction(f::Function)
    lock(LOCK) do
        database = handle()
        DBInterface.execute(database, "BEGIN IMMEDIATE")
        try
            value = f(database)
            DBInterface.execute(database, "COMMIT")
            value
        catch
            try
                DBInterface.execute(database, "ROLLBACK")
            catch rollback_error
                @error "Rollback failed" exception = rollback_error
            end
            rethrow()
        end
    end
end

"Strip `--` line comments from a SQL chunk."
function strip_sql_comments(chunk::AbstractString)
    kept = String[]
    for line in split(chunk, '\n')
        stripped = strip(line)
        (isempty(stripped) || startswith(stripped, "--")) && continue
        push!(kept, line)
    end
    strip(join(kept, '\n'))
end

"Create the schema if it is missing (idempotent)."
function ensure_schema(path::AbstractString = joinpath(AppConfig.db_dir(), "schema.sql"))
    isfile(path) || error("Schema file not found: $path")
    script = read(path, String)
    lock(LOCK) do
        database = handle()
        for chunk in split(script, ';')
            statement = strip_sql_comments(chunk)
            isempty(statement) && continue
            DBInterface.execute(database, statement)
        end
    end
    nothing
end

end
