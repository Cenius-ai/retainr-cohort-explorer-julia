"""
Server-side input validation for the auth and cohort forms.

Validation happens at the boundary: the HTTP layer hands raw form values here and
receives either clean typed data or per-field messages that the form re-renders.
"""
module Validation

using Dates

using ..Common

export CohortInput, validate_cohort, validate_login, validate_signup,
       MAX_COHORT_SIZE, EMAIL_PATTERN, MIN_PASSWORD_LENGTH

const MAX_COHORT_SIZE = 50_000_000
const MIN_PASSWORD_LENGTH = 8
const MAX_EMAIL_LENGTH = 254
const EMAIL_PATTERN = r"^[^@\s]+@[^@\s]+\.[A-Za-z]{2,}$"

struct CohortInput
    name::String
    channel::String
    signup_week::String
    size::Int
    weeks::Dict{Int,Int}
end

"Read a form field as a trimmed string, tolerating arrays and `nothing`."
function field_as_string(fields, key::AbstractString)
    value = get(fields, key, "")
    value === nothing && return ""
    if value isa AbstractVector
        value = isempty(value) ? "" : value[1]
    end
    strip(String(value))
end

"Convert an ISO date to the Monday of that ISO week."
function monday_of(value::Date)
    offset = Dates.dayofweek(value) - 1
    value - Dates.Day(offset)
end

"""
    validate_cohort(fields)

Validate the cohort form. Returns `(values, errors, input)` where `values` is the
echoable form state, `errors` is an empty `Dict` when the input is valid, and
`input` is the typed `CohortInput` (or `nothing`).
"""
function validate_cohort(fields)
    errors = Dict{Symbol,String}()
    values = Dict{Symbol,Any}()
    values[:name] = field_as_string(fields, "name")
    values[:channel] = field_as_string(fields, "channel")
    values[:signup_week] = field_as_string(fields, "signup_week")
    values[:size] = field_as_string(fields, "size")

    name = String(values[:name])
    if isempty(name)
        errors[:name] = "Give the cohort a name."
    elseif length(name) > 80
        errors[:name] = "Keep the name to 80 characters or fewer."
    end

    channel = String(values[:channel])
    if isempty(channel)
        errors[:channel] = "Choose an acquisition channel."
    elseif !(channel in CHANNEL_OPTIONS)
        errors[:channel] = "Choose one of the listed acquisition channels."
    end

    raw_week = String(values[:signup_week])
    week_date = isempty(raw_week) ? nothing : tryparse(Date, raw_week, dateformat"yyyy-mm-dd")
    if week_date === nothing
        errors[:signup_week] = "Pick the week the cohort signed up in."
    end

    size = tryparse(Int, replace(String(values[:size]), "," => ""))
    if size === nothing
        errors[:size] = "Cohort size must be a whole number."
    elseif size <= 0
        errors[:size] = "Cohort size must be at least 1."
    elseif size > MAX_COHORT_SIZE
        errors[:size] = "Cohort size must be $(MAX_COHORT_SIZE) or fewer."
    end

    weeks = Dict{Int,String}()
    for week in COHORT_WEEKS
        key = "week_$(week)"
        raw = field_as_string(fields, key)
        weeks[week] = raw
    end
    values[:weeks] = weeks

    parsed_weeks = Dict{Int,Int}()
    if size !== nothing && size > 0
        for week in COHORT_WEEKS
            raw = weeks[week]
            isempty(raw) && continue
            retained = tryparse(Int, replace(raw, "," => ""))
            if retained === nothing
                errors[Symbol("week_$(week)")] = "Use a whole number of retained users."
            elseif retained < 0
                errors[Symbol("week_$(week)")] = "Retained users cannot be negative."
            elseif retained > size
                errors[Symbol("week_$(week)")] = "Retained users cannot exceed the cohort size ($(size))."
            else
                parsed_weeks[week] = retained
            end
        end
    end

    isempty(errors) || return (values, errors, nothing)
    parsed_weeks[0] = get(parsed_weeks, 0, size)

    input = CohortInput(name, channel, string(monday_of(week_date)), size, parsed_weeks)
    (values, Dict{Symbol,String}(), input)
end

"""
    validate_login(fields)

Returns `(identifier, password, errors)`. The password is *not* echoed back.
"""
function validate_login(fields)
    errors = Dict{Symbol,String}()
    identifier = field_as_string(fields, "email")
    password = get(fields, "password", "")
    password = password isa AbstractVector ? (isempty(password) ? "" : String(password[1])) : String(password)

    isempty(identifier) && (errors[:email] = "Enter the email or username you signed up with.")
    isempty(password) && (errors[:password] = "Enter your password.")
    (identifier, password, errors)
end

"""
    validate_signup(fields)

Returns `(email, password, errors)` with inline, specific messages.
"""
function validate_signup(fields)
    errors = Dict{Symbol,String}()
    email = lowercase(field_as_string(fields, "email"))
    raw_password = get(fields, "password", "")
    password = raw_password isa AbstractVector ? (isempty(raw_password) ? "" : String(raw_password[1])) : String(raw_password)

    if isempty(email)
        errors[:email] = "Enter your email address."
    elseif length(email) > MAX_EMAIL_LENGTH
        errors[:email] = "That email address is too long."
    elseif match(EMAIL_PATTERN, email) === nothing
        errors[:email] = "Enter a valid email address, e.g. analyst@company.com."
    end

    if isempty(password)
        errors[:password] = "Choose a password."
    elseif length(password) < MIN_PASSWORD_LENGTH
        errors[:password] = "Use at least $(MIN_PASSWORD_LENGTH) characters."
    end

    (email, password, errors)
end

end
