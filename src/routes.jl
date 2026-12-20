"""
Route handlers and registration.

Every authenticated handler resolves the signed-in user from the session cookie
first and scopes its queries to that user id; anything else is a redirect to the
sign-in screen or a 404, never a cross-workspace read.
"""
module Routes

using Dates

import JSON
import Genie.Router
using Genie.Router: GET, POST

using ..DB
using ..CSVImport
using ..Common
using ..Models
using ..Security
using ..Validation
using ..Web

using ..AuthPages
using ..CohortPages
using ..DashboardPage
using ..ErrorPage
using ..UploadPage

export register!

# A fixed, well-formed hash so the failed-login path does the same amount of work
# whether or not the identifier exists (no account enumeration by timing).
const DUMMY_HASH = "0" ^ 64
const DUMMY_SALT = "0" ^ 32

const BARE_ERROR_HTML = """
<!DOCTYPE html>
<html lang="en">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Something went wrong · Retainr</title></head>
<body><main><h1>Something went wrong</h1><p>Nothing was changed. <a href="/">Back to Retainr</a></p></main></body>
</html>
"""

"Cohort id from the path, or `nothing` when it is not a positive integer."
function cohort_id_param()
    parsed = tryparse(Int, String(Web.path_param("id", "")))
    (parsed === nothing || parsed <= 0) ? nothing : parsed
end

"Resolve the page context or `nothing` when the visitor is not signed in."
function signed_in_context(active::AbstractString)
    (notice, error) = Web.flash_from_query()
    Web.page_context(active; notice = notice, error = error)
end

login_redirect() = Web.redirect_to("/login")

not_found(ctx, message = "That cohort is not in your workspace.") =
    Web.html_response(ErrorPage.not_found_page(ctx, message); status = 404)

"""
    guarded(handler)

Wrap a handler so an unexpected exception is logged in full but answered with a
generic 500 page — no stack traces or internals reach the client.
"""
function guarded(handler::Function)
    () -> try
        handler()
    catch err
        println(stderr, "\n[Retainr] unhandled error in handler")
        showerror(stderr, err, catch_backtrace())
        println(stderr)
        flush(stderr)
        ctx = try
            signed_in_context("/")
        catch
            nothing
        end
        ctx === nothing && return Web.html_response(BARE_ERROR_HTML; status = 500)
        Web.html_response(ErrorPage.internal_error_page(ctx); status = 500)
    end
end

# ------------------------------------------------------------------ auth

function get_login()
    Models.session_user(Web.session_token()) === nothing || return Web.redirect_to("/")
    (_, error) = Web.flash_from_query()
    Web.html_response(AuthPages.login_page(banner = error))
end

function post_login()
    fields = Web.form_fields()
    (identifier, password, errors) = Validation.validate_login(fields)
    if !isempty(errors)
        return Web.html_response(AuthPages.login_page(identifier = identifier, errors = errors); status = 422)
    end

    user = Models.find_user_by_login(identifier)
    credentials = user === nothing ? nothing :
        DB.row("SELECT password_hash, password_salt FROM users WHERE id = ?", (user.id,))

    verified = if credentials === nothing
        Security.verify_password(password, DUMMY_HASH, DUMMY_SALT) # constant work, always false
        false
    else
        Security.verify_password(password, credentials[:password_hash], credentials[:password_salt])
    end

    if !verified
        return Web.html_response(AuthPages.login_page(identifier = identifier,
            banner = "That email and password combination did not match. Try again."); status = 401)
    end

    Models.purge_expired_sessions()
    (token, _) = Models.create_session(user.id)
    Web.redirect_to("/"; cookies = [Web.session_cookie(token)])
end

function get_signup()
    Models.session_user(Web.session_token()) === nothing || return Web.redirect_to("/")
    Web.html_response(AuthPages.signup_page())
end

function post_signup()
    fields = Web.form_fields()
    (email, password, errors) = Validation.validate_signup(fields)
    if !isempty(errors)
        return Web.html_response(AuthPages.signup_page(email = email, errors = errors); status = 422)
    end
    if Models.find_user_by_email(email) !== nothing
        return Web.html_response(AuthPages.signup_page(email = email,
            banner = "An account with that email already exists — sign in instead."); status = 409)
    end

    user = Models.create_user(email, password)
    (token, _) = Models.create_session(user.id)
    Web.redirect_to("/"; cookies = [Web.session_cookie(token)])
end

function post_logout()
    ctx = signed_in_context("/")
    fields = Web.form_fields()
    if ctx !== nothing && !Web.valid_csrf(fields, ctx.csrf)
        return Web.redirect_to("/?error=forbidden")
    end
    Models.destroy_session(Web.session_token())
    Web.redirect_to("/login?notice=signed-out"; cookies = [Web.clear_session_cookie()])
end

# ------------------------------------------------------------- dashboard

function get_dashboard()
    ctx = signed_in_context("/")
    ctx === nothing && return login_redirect()
    cohorts = Models.list_cohorts(ctx.user.id)
    retention = Models.retention_for(ctx.user.id)
    Web.html_response(DashboardPage.dashboard_page(ctx, cohorts, retention))
end

# --------------------------------------------------------------- cohorts

function get_cohorts()
    ctx = signed_in_context("/cohorts")
    ctx === nothing && return login_redirect()
    channel = something(Web.query_param("channel", ""), "")
    cohorts = Models.list_cohorts(ctx.user.id; channel = channel)
    retention = Models.retention_for(ctx.user.id)
    Web.html_response(CohortPages.cohorts_page(ctx, cohorts, retention;
        active_channel = channel, all_channels = Models.list_channels(ctx.user.id)))
end

"Monday of the current week — a sensible default for a new cohort's signup week."
function current_week_start()
    today = Dates.today()
    today - Dates.Day(Dates.dayofweek(today) - 1)
end

blank_values() = Dict{Symbol,Any}(
    :name => "", :channel => "Organic Search",
    :signup_week => string(current_week_start()), :size => "",
    :weeks => Dict{Int,String}(),
)

function get_cohort_new()
    ctx = signed_in_context("/cohorts/new")
    ctx === nothing && return login_redirect()
    Web.html_response(CohortPages.cohort_form_page(ctx, nothing, blank_values(), nothing; mode = :new))
end

function post_cohorts()
    ctx = signed_in_context("/cohorts")
    ctx === nothing && return login_redirect()
    fields = Web.form_fields()
    Web.valid_csrf(fields, ctx.csrf) || return Web.redirect_to("/cohorts/new?error=forbidden")

    (values, errors, input) = Validation.validate_cohort(fields)
    if !isempty(errors)
        return Web.html_response(CohortPages.cohort_form_page(ctx, nothing, values, errors; mode = :new); status = 422)
    end

    cohort_id = DB.transaction() do _
        id = Models.create_cohort(ctx.user.id; name = input.name, channel = input.channel,
                                  signup_week = input.signup_week, size = input.size)
        for (week, retained) in input.weeks
            Models.upsert_retention_week(id, week, retained)
        end
        id
    end

    Web.redirect_to("/cohorts/$(cohort_id)?notice=cohort-created")
end

function get_cohort_show()
    ctx = signed_in_context("/cohorts")
    ctx === nothing && return login_redirect()
    id = cohort_id_param()
    id === nothing && return not_found(ctx)
    cohort = Models.get_cohort(ctx.user.id, id)
    cohort === nothing && return not_found(ctx)
    weeks = Models.retention_map(ctx.user.id, id)
    Web.html_response(CohortPages.cohort_show_page(ctx, cohort, weeks))
end

function get_cohort_edit()
    ctx = signed_in_context("/cohorts")
    ctx === nothing && return login_redirect()
    id = cohort_id_param()
    id === nothing && return not_found(ctx)
    cohort = Models.get_cohort(ctx.user.id, id)
    cohort === nothing && return not_found(ctx)
    weeks = Models.retention_map(ctx.user.id, id)
    values = Dict{Symbol,Any}(
        :name => cohort.name, :channel => cohort.channel,
        :signup_week => cohort.signup_week, :size => string(cohort.size),
        :weeks => Dict{Int,String}(week => string(retained) for (week, retained) in weeks),
    )
    Web.html_response(CohortPages.cohort_form_page(ctx, cohort, values, nothing; mode = :edit))
end

function post_cohort_update()
    ctx = signed_in_context("/cohorts")
    ctx === nothing && return login_redirect()
    id = cohort_id_param()
    id === nothing && return not_found(ctx)
    cohort = Models.get_cohort(ctx.user.id, id)
    cohort === nothing && return not_found(ctx)

    fields = Web.form_fields()
    Web.valid_csrf(fields, ctx.csrf) || return Web.redirect_to("/cohorts/$(id)/edit?error=forbidden")

    (values, errors, input) = Validation.validate_cohort(fields)
    if !isempty(errors)
        return Web.html_response(CohortPages.cohort_form_page(ctx, cohort, values, errors; mode = :edit); status = 422)
    end

    DB.transaction() do _
        Models.update_cohort(ctx.user.id, id; name = input.name, channel = input.channel,
                             signup_week = input.signup_week, size = input.size)
        DB.execute("DELETE FROM retention_weeks WHERE cohort_id = ?", (id,))
        for (week, retained) in input.weeks
            Models.upsert_retention_week(id, week, retained)
        end
    end

    Web.redirect_to("/cohorts/$(id)?notice=cohort-updated")
end

function post_cohort_delete()
    ctx = signed_in_context("/cohorts")
    ctx === nothing && return login_redirect()
    id = cohort_id_param()
    id === nothing && return not_found(ctx)
    cohort = Models.get_cohort(ctx.user.id, id)
    cohort === nothing && return not_found(ctx)

    fields = Web.form_fields()
    Web.valid_csrf(fields, ctx.csrf) || return Web.redirect_to("/cohorts/$(id)?error=forbidden")

    Models.delete_cohort(ctx.user.id, id)
    Web.redirect_to("/cohorts?notice=cohort-deleted")
end

# ---------------------------------------------------------------- upload

function get_upload()
    ctx = signed_in_context("/upload")
    ctx === nothing && return login_redirect()
    Web.html_response(UploadPage.upload_page(ctx, nothing))
end

"Validate the uploaded file's size/type and decode it as UTF-8 text."
function read_csv_upload(file)
    file === nothing && return (nothing, "Choose a CSV file to upload.")
    isempty(file.data) && return (nothing, "That file is empty.")
    length(file.data) > CSVImport.MAX_UPLOAD_BYTES &&
        return (nothing, "That file is larger than 2 MB — split it and try again.")
    isvalid(String, file.data) || return (nothing, "That file is not valid UTF-8 text.")
    lower_name = lowercase(String(file.name))
    (endswith(lower_name, ".csv") || endswith(lower_name, ".txt")) ||
        return (nothing, "Upload a .csv file — the template download is a good starting point.")
    (String(copy(file.data)), nothing)
end

function post_upload()
    ctx = signed_in_context("/upload")
    ctx === nothing && return login_redirect()
    fields = Web.form_fields()
    Web.valid_csrf(fields, ctx.csrf) || return Web.redirect_to("/upload?error=forbidden")

    String(get(fields, "action", "preview")) == "import" && return import_staged(ctx, fields)

    files = Web.uploaded_files()
    (text, problem) = read_csv_upload(get(files, "csv", nothing))
    if problem !== nothing
        return Web.html_response(UploadPage.upload_page(ctx, nothing; banner = problem); status = 422)
    end

    (cohorts, errors, warnings) = CSVImport.parse_cohorts(text)
    if !isempty(errors)
        return Web.html_response(UploadPage.upload_page(ctx, nothing;
            errors = errors, warnings = warnings); status = 422)
    end

    token = Models.stage_import(ctx.user.id, encode_staged(cohorts))
    Web.html_response(UploadPage.upload_page(ctx, (token = token, cohorts = cohorts); warnings = warnings))
end

function import_staged(ctx, fields)
    token = String(get(fields, "token", ""))
    payload = isempty(token) ? nothing : Models.take_staged_import(ctx.user.id, token)
    payload === nothing && return Web.html_response(UploadPage.upload_page(ctx, nothing;
        banner = "That preview expired — choose the file again to re-validate it."); status = 422)

    cohorts = decode_staged(payload)
    isempty(cohorts) && return Web.html_response(UploadPage.upload_page(ctx, nothing;
        banner = "That preview contained no rows. Try the file again."); status = 422)

    created = CSVImport.import_cohorts(ctx.user.id, cohorts)
    Web.redirect_to("/cohorts?notice=imported&count=$(created)")
end

encode_staged(cohorts::Vector{ParsedCohort}) = JSON.json([
    Dict("name" => parsed.name, "channel" => parsed.channel, "signup_week" => parsed.signup_week,
         "size" => parsed.size,
         "weeks" => Dict(string(week) => retained for (week, retained) in parsed.weeks))
    for parsed in cohorts
])

function decode_staged(payload::AbstractString)
    parsed = try
        JSON.parse(payload)
    catch err
        @error "Staged import payload was not valid JSON" exception = err
        return ParsedCohort[]
    end
    parsed isa AbstractVector || return ParsedCohort[]
    collected = ParsedCohort[]
    for entry in parsed
        weeks = Dict{Int,Int}()
        for (week, retained) in get(entry, "weeks", Dict{String,Any}())
            weeks[parse(Int, week)] = Int(retained)
        end
        push!(collected, ParsedCohort(0, String(entry["name"]), String(entry["channel"]),
                                      String(entry["signup_week"]), Int(entry["size"]), weeks))
    end
    collected
end

get_template() = Web.text_response(CSVImport.template_csv(); content_type = "text/csv; charset=utf-8",
    extra_headers = ["Content-Disposition" => "attachment; filename=\"retainr-cohort-template.csv\""])

# ----------------------------------------------------------------- misc

get_health() = Web.text_response("ok")

"Register every route on the Genie router."
function register!()
    Router.route("/", guarded(get_dashboard); method = GET, named = :dashboard)
    Router.route("/health", get_health; method = GET, named = :health)

    Router.route("/login", guarded(get_login); method = GET, named = :login)
    Router.route("/login", guarded(post_login); method = POST)
    Router.route("/signup", guarded(get_signup); method = GET, named = :signup)
    Router.route("/signup", guarded(post_signup); method = POST)
    Router.route("/logout", guarded(post_logout); method = POST, named = :logout)

    # Genie matches routes newest-first (routes() is reversed), so the generic
    # `/cohorts/:id` patterns are registered before their literal siblings.
    Router.route("/cohorts/:id", guarded(get_cohort_show); method = GET, named = :cohort_show)
    Router.route("/cohorts/:id", guarded(post_cohort_update); method = POST)
    Router.route("/cohorts/:id/edit", guarded(get_cohort_edit); method = GET, named = :cohort_edit)
    Router.route("/cohorts/:id/delete", guarded(post_cohort_delete); method = POST)
    Router.route("/cohorts", guarded(get_cohorts); method = GET, named = :cohorts)
    Router.route("/cohorts", guarded(post_cohorts); method = POST)
    Router.route("/cohorts/new", guarded(get_cohort_new); method = GET, named = :cohort_new)

    Router.route("/upload", guarded(get_upload); method = GET, named = :upload)
    Router.route("/upload", guarded(post_upload); method = POST)
    Router.route("/upload/template.csv", guarded(get_template); method = GET, named = :csv_template)

    nothing
end

end
