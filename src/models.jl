"""
Data access layer: users, sessions, cohorts and retention weeks.

Every cohort query is scoped by `user_id` taken from the session, so one
analyst can never read or write another analyst's workspace.
"""
module Models

using Dates

using ..DB
using ..Security

export User, Cohort
export create_user, find_user_by_id, find_user_by_email, find_user_by_login,
       build_demo_user,
       create_session, session_user, destroy_session, purge_expired_sessions,
       list_cohorts, get_cohort, create_cohort, update_cohort, delete_cohort,
       retention_map, retention_for, cohort_count, upsert_retention_week,
       stage_import, take_staged_import, list_channels

struct User
    id::Int
    email::String
    username::String
    created_at::String
end

struct Cohort
    id::Int
    user_id::Int
    name::String
    channel::String
    signup_week::String
    size::Int
    created_at::String
    updated_at::String
end

to_user(record) = record === nothing ? nothing :
    User(Int(record[:id]), String(record[:email]), String(record[:username]), String(record[:created_at]))

function to_cohort(record)
    record === nothing && return nothing
    Cohort(Int(record[:id]), Int(record[:user_id]), String(record[:name]),
           String(record[:acquisition_channel]), String(record[:signup_week]),
           Int(record[:size]), String(record[:created_at]), String(record[:updated_at]))
end

# ---------------------------------------------------------------- users

"Create a user, hashing the password through the app's own PBKDF2 path."
function create_user(email::AbstractString, password::AbstractString;
                     username::Union{Nothing,AbstractString} = nothing)
    normalised_email = lowercase(strip(email))
    handle = username === nothing ? default_username(normalised_email) : lowercase(strip(username))
    hash_hex, salt_hex = hash_password(password)
    id = insert("INSERT INTO users (email, username, password_hash, password_salt, created_at)
                 VALUES (?, ?, ?, ?, ?)",
                (normalised_email, handle, hash_hex, salt_hex, now_iso()))
    find_user_by_id(id)
end

"Derive a unique username from an email local-part, falling back to a numeric suffix."
function default_username(email::AbstractString)
    matched = match(r"^([^@]+)", email)
    base = replace(matched === nothing ? "analyst" : matched.captures[1], r"[^a-z0-9_]" => "")
    candidate = isempty(base) ? "analyst" : base
    attempt = candidate
    counter = 1
    while row("SELECT id FROM users WHERE username = ?", (attempt,)) !== nothing
        counter += 1
        attempt = "$(candidate)$(counter)"
    end
    attempt
end

find_user_by_id(id::Integer) =
    to_user(row("SELECT id, email, username, created_at FROM users WHERE id = ?", (Int(id),)))

find_user_by_email(email::AbstractString) =
    to_user(row("SELECT id, email, username, created_at FROM users WHERE lower(email) = ?",
                (lowercase(strip(email)),)))

"Look a user up by email *or* username — the login form accepts both."
find_user_by_login(identifier::AbstractString) =
    to_user(row("SELECT id, email, username, created_at FROM users
                 WHERE lower(email) = ? OR lower(username) = ?",
                (lowercase(strip(identifier)), lowercase(strip(identifier)))))

"""
    build_demo_user(email, username, password)

Idempotently ensure the demo account exists and its password verifies through the
normal login path. Returns the user.
"""
function build_demo_user(email::AbstractString, username::AbstractString, password::AbstractString)
    existing = find_user_by_email(email)
    if existing === nothing
        return create_user(email, password; username = username)
    end
    credentials = row("SELECT password_hash, password_salt FROM users WHERE id = ?", (existing.id,))
    if !Security.verify_password(password, credentials[:password_hash], credentials[:password_salt])
        hash_hex, salt_hex = hash_password(password)
        execute("UPDATE users SET password_hash = ?, password_salt = ? WHERE id = ?",
                (hash_hex, salt_hex, existing.id))
    end
    existing
end

# ------------------------------------------------------------- sessions

"Create a server-side session row and return `(token, csrf_token)`."
function create_session(user_id::Integer)
    token = Security.random_hex(32)
    csrf = Security.random_hex(24)
    expires = string(Dates.now(Dates.UTC) + Dates.Day(7))
    insert("INSERT INTO sessions (token, user_id, csrf_token, created_at, expires_at)
            VALUES (?, ?, ?, ?, ?)", (token, Int(user_id), csrf, now_iso(), expires))
    (token, csrf)
end

"Resolve a session cookie to `(user, csrf_token)` or `nothing`."
function session_user(token::Union{Nothing,AbstractString})
    (token === nothing || isempty(token)) && return nothing
    record = row("SELECT s.csrf_token, s.expires_at, u.id, u.email, u.username, u.created_at
                  FROM sessions s JOIN users u ON u.id = s.user_id
                  WHERE s.token = ?", (String(token),))
    record === nothing && return nothing
    if String(record[:expires_at]) < now_iso()
        execute("DELETE FROM sessions WHERE token = ?", (String(token),))
        return nothing
    end
    (User(Int(record[:id]), String(record[:email]), String(record[:username]),
          String(record[:created_at])), String(record[:csrf_token]))
end

function destroy_session(token::Union{Nothing,AbstractString})
    (token === nothing || isempty(token)) && return nothing
    execute("DELETE FROM sessions WHERE token = ?", (String(token),))
    nothing
end

purge_expired_sessions() = execute("DELETE FROM sessions WHERE expires_at < ?", (now_iso(),))

# -------------------------------------------------------------- cohorts

const COHORT_COLUMNS = "id, user_id, name, acquisition_channel, signup_week, size, created_at, updated_at"

function list_cohorts(user_id::Integer; channel::Union{Nothing,AbstractString} = nothing)
    if channel === nothing || isempty(channel)
        to_cohort.(rows("SELECT $COHORT_COLUMNS FROM cohorts WHERE user_id = ?
                         ORDER BY signup_week DESC, id DESC", (Int(user_id),)))
    else
        to_cohort.(rows("SELECT $COHORT_COLUMNS FROM cohorts WHERE user_id = ? AND acquisition_channel = ?
                         ORDER BY signup_week DESC, id DESC", (Int(user_id), String(channel))))
    end
end

"Fetch a single cohort owned by `user_id` (any other id returns `nothing` → 404)."
get_cohort(user_id::Integer, id::Integer) =
    to_cohort(row("SELECT $COHORT_COLUMNS FROM cohorts WHERE id = ? AND user_id = ?",
                  (Int(id), Int(user_id))))

function create_cohort(user_id::Integer; name, channel, signup_week, size)
    timestamp = now_iso()
    insert("INSERT INTO cohorts (user_id, name, acquisition_channel, signup_week, size, created_at, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?)",
           (Int(user_id), String(name), String(channel), String(signup_week), Int(size), timestamp, timestamp))
end

function update_cohort(user_id::Integer, id::Integer; name, channel, signup_week, size)
    execute("UPDATE cohorts SET name = ?, acquisition_channel = ?, signup_week = ?, size = ?, updated_at = ?
             WHERE id = ? AND user_id = ?",
            (String(name), String(channel), String(signup_week), Int(size), now_iso(), Int(id), Int(user_id)))
end

delete_cohort(user_id::Integer, id::Integer) =
    execute("DELETE FROM cohorts WHERE id = ? AND user_id = ?", (Int(id), Int(user_id)))

cohort_count(user_id::Integer) =
    Int(row("SELECT COUNT(*) AS n FROM cohorts WHERE user_id = ?", (Int(user_id),))[:n])

"Distinct acquisition channels present in a workspace, most cohorts first."
list_channels(user_id::Integer) =
    String[String(r[:acquisition_channel]) for r in rows(
        "SELECT acquisition_channel, COUNT(*) AS n FROM cohorts WHERE user_id = ?
         GROUP BY acquisition_channel ORDER BY n DESC, acquisition_channel ASC", (Int(user_id),))]

# ----------------------------------------------------------- retention

"Retention rows for one owned cohort as `Dict{week => retained}`."
function retention_map(user_id::Integer, cohort_id::Integer)
    records = rows("SELECT rw.week_index, rw.retained_users
                    FROM retention_weeks rw
                    JOIN cohorts c ON c.id = rw.cohort_id
                    WHERE rw.cohort_id = ? AND c.user_id = ?
                    ORDER BY rw.week_index ASC", (Int(cohort_id), Int(user_id)))
    Dict{Int,Int}(Int(r[:week_index]) => Int(r[:retained_users]) for r in records)
end

"Retention rows for every cohort in the workspace, keyed by cohort id."
function retention_for(user_id::Integer)
    records = rows("SELECT rw.cohort_id, rw.week_index, rw.retained_users
                    FROM retention_weeks rw
                    JOIN cohorts c ON c.id = rw.cohort_id
                    WHERE c.user_id = ?
                    ORDER BY rw.cohort_id ASC, rw.week_index ASC", (Int(user_id),))
    result = Dict{Int,Dict{Int,Int}}()
    for record in records
        bucket = get!(result, Int(record[:cohort_id]), Dict{Int,Int}())
        bucket[Int(record[:week_index])] = Int(record[:retained_users])
    end
    result
end

"Insert or replace one weekly retained-users value."
upsert_retention_week(cohort_id::Integer, week_index::Integer, retained::Integer) =
    execute("INSERT INTO retention_weeks (cohort_id, week_index, retained_users)
             VALUES (?, ?, ?)
             ON CONFLICT(cohort_id, week_index) DO UPDATE SET retained_users = excluded.retained_users",
            (Int(cohort_id), Int(week_index), Int(retained)))

# ------------------------------------------------------- staged imports

"Persist a parsed-but-unconfirmed CSV payload; returns its one-time token."
function stage_import(user_id::Integer, payload::AbstractString)
    token = Security.random_hex(20)
    insert("INSERT INTO staged_imports (token, user_id, payload, created_at) VALUES (?, ?, ?, ?)",
           (token, Int(user_id), String(payload), now_iso()))
    token
end

"Pop a staged import belonging to `user_id`; returns `nothing` when absent."
function take_staged_import(user_id::Integer, token::AbstractString)
    record = row("SELECT payload FROM staged_imports WHERE token = ? AND user_id = ?",
                 (String(token), Int(user_id)))
    record === nothing && return nothing
    execute("DELETE FROM staged_imports WHERE token = ? AND user_id = ?", (String(token), Int(user_id)))
    String(record[:payload])
end

end
