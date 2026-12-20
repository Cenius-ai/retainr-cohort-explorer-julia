using Test
using Dates
using Random

using Retainr
using Retainr: AppConfig, Security, Validation, CSVImport, Metrics, Models, DB, Web, Routes, Seed
using HTTP
import Genie

const TEST_PORT = 8977
const SERVER_TASK = Ref{Any}(nothing)

"Point the process at a throwaway database and create the schema."
function fresh_database!()
    DB.close_handle!()
    dir = mktempdir()
    database = DB.connect(joinpath(dir, "retainr-test.db"))
    DB.set_handle!(database)
    DB.ensure_schema()
    database
end

"Start the Genie server once for the HTTP-level tests."
function ensure_server!()
    SERVER_TASK[] !== nothing && return
    Genie.config.server_document_root = AppConfig.public_root()
    Genie.config.server_handle_static_files = true
    Genie.config.log_requests = false
    Genie.config.websockets_server = false
    Genie.config.run_as_server = true
    Routes.register!()
    SERVER_TASK[] = @async Genie.up(TEST_PORT, "0.0.0.0"; async = true)
    for _ in 1:120
        result = try
            HTTP.get("http://127.0.0.1:$(TEST_PORT)/health"; status_exception = false, readtimeout = 2)
        catch
            nothing
        end
        result !== nothing && result.status == 200 && return
        sleep(0.5)
    end
    error("Test server did not start on port $(TEST_PORT)")
end

url(path) = "http://127.0.0.1:$(TEST_PORT)$(path)"

function get_page(path; cookie = nothing, follow_redirects = false)
    headers = cookie === nothing ? Pair{String,String}[] : ["Cookie" => cookie]
    HTTP.get(url(path), headers; status_exception = false, redirect = follow_redirects)
end

function form_body(fields)
    join(["$(HTTP.URIs.escapeuri(string(k)))=$(HTTP.URIs.escapeuri(string(v)))" for (k, v) in fields], "&")
end

function post_form(path, fields; cookie = nothing)
    headers = ["Content-Type" => "application/x-www-form-urlencoded"]
    cookie === nothing || push!(headers, "Cookie" => cookie)
    HTTP.post(url(path), headers, form_body(fields); status_exception = false, redirect = false)
end

"Extract the session cookie (name=value) from a Set-Cookie response header."
function session_cookie_from(response)
    raw = HTTP.header(response, "Set-Cookie")
    isempty(raw) && return nothing
    strip(split(raw, ';')[1])
end

"Pull the CSRF token out of a rendered form."
function csrf_token(html)
    matched = match(r"name=\"_csrf\" value=\"([0-9a-zA-Z]+)\"", html)
    matched === nothing ? nothing : matched.captures[1]
end

function login(identifier, password)
    response = post_form("/login", ["email" => identifier, "password" => password])
    (response, session_cookie_from(response))
end

@testset "Retainr Cohort Explorer" begin

    fresh_database!()
    Seed.seed!()

    @testset "password hashing" begin
        (hash_hex, salt_hex) = Security.hash_password("correct horse")
        @test length(hash_hex) == 64
        @test length(salt_hex) == 32
        @test Security.verify_password("correct horse", hash_hex, salt_hex)
        @test !Security.verify_password("wrong horse", hash_hex, salt_hex)
        @test !Security.verify_password("correct horse", hash_hex, "00" ^ 16)
        @test !Security.verify_password("correct horse", "", "")
        (other_hash, other_salt) = Security.hash_password("correct horse")
        @test other_salt != salt_hex
        @test other_hash != hash_hex
        @test Security.constant_time_equals("abc", "abc")
        @test !Security.constant_time_equals("abc", "abd")
        @test !Security.constant_time_equals("abc", "abcd")
    end

    @testset "html escaping" begin
        @test Security.escape_html("<script>alert('x')</script>") ==
              "&lt;script&gt;alert(&#39;x&#39;)&lt;/script&gt;"
        @test Security.escape_html("a & b \"c\"") == "a &amp; b &quot;c&quot;"
        @test Security.escape_html(nothing) == ""
        @test Security.escape_html(42) == "42"
    end

    @testset "form validation" begin
        base = Dict{String,Any}(
            "name" => "September 2024", "channel" => "Organic Search",
            "signup_week" => "2024-09-04", "size" => "1200",
            "week_1" => "600", "week_2" => "420",
        )
        (values, errors, input) = Validation.validate_cohort(base)
        @test isempty(errors)
        @test input isa Validation.CohortInput
        @test input.size == 1200
        @test input.signup_week == "2024-09-02"   # snapped to the Monday
        @test input.weeks[0] == 1200              # week 0 defaults to the size
        @test input.weeks[1] == 600

        for (field, bad) in [("size", "0"), ("size", "-5"), ("size", "abc")]
            broken = copy(base); broken[field] = bad
            (_, field_errors, parsed) = Validation.validate_cohort(broken)
            @test haskey(field_errors, :size)
            @test parsed === nothing
        end

        too_many = copy(base); too_many["week_1"] = "5000"
        (_, errors_too_many, _) = Validation.validate_cohort(too_many)
        @test haskey(errors_too_many, :week_1)

        unknown_channel = copy(base); unknown_channel["channel"] = "Carrier pigeon"
        (_, errors_channel, _) = Validation.validate_cohort(unknown_channel)
        @test haskey(errors_channel, :channel)

        bad_week = copy(base); bad_week["signup_week"] = "not-a-date"
        (_, errors_week, _) = Validation.validate_cohort(bad_week)
        @test haskey(errors_week, :signup_week)

        no_name = copy(base); no_name["name"] = "  "
        (_, errors_name, _) = Validation.validate_cohort(no_name)
        @test haskey(errors_name, :name)

        (email, password, signup_errors) = Validation.validate_signup(
            Dict{String,Any}("email" => "analyst@example.com", "password" => "longenough"))
        @test isempty(signup_errors)
        @test email == "analyst@example.com"
        @test password == "longenough"

        (_, _, short_password) = Validation.validate_signup(
            Dict{String,Any}("email" => "analyst@example.com", "password" => "short"))
        @test haskey(short_password, :password)

        (_, _, bad_email) = Validation.validate_signup(
            Dict{String,Any}("email" => "not-an-email", "password" => "longenough"))
        @test haskey(bad_email, :email)

        (_, _, empty_login) = Validation.validate_login(Dict{String,Any}())
        @test haskey(empty_login, :email) && haskey(empty_login, :password)
    end

    @testset "metrics" begin
        @test Metrics.percent(50, 100) == 50.0
        @test Metrics.percent(5, 0) === nothing
        @test Metrics.percent(200, 100) == 100.0
        @test Metrics.format_int(1234567) == "1,234,567"
        @test Metrics.format_int(42) == "42"
        @test Metrics.format_pct(43.3333) == "43.3%"
        @test Metrics.format_pct(nothing) == "—"

        cohort_a = Models.Cohort(1, 1, "A", "Organic Search", "2024-09-02", 100,
                                 "2024-09-02", "2024-09-02")
        cohort_b = Models.Cohort(2, 1, "B", "Organic Search", "2024-09-09", 100,
                                 "2024-09-09", "2024-09-09")
        retention = Dict(
            1 => Dict(0 => 100, 1 => 50, 2 => 30),
            2 => Dict(0 => 100, 1 => 30),
        )
        (table, max_week) = Metrics.retention_matrix([cohort_a, cohort_b], retention)
        @test max_week == 2
        @test length(table) == 2
        @test table[1].cells[1].pct == 100.0        # week 0 baseline
        @test table[1].cells[2].pct == 50.0
        @test table[2].cells[3].pct === nothing     # missing week
        @test table[1].week1_pct == 50.0
        @test table[1].final_week == 2

        channels = Metrics.channel_churn([cohort_a, cohort_b], retention)
        @test length(channels) == 1
        @test channels[1].channel == "Organic Search"
        @test channels[1].cohorts == 2
        @test channels[1].size == 200
        @test channels[1].retained_week1 == 80       # pooled retained users
        @test channels[1].retention_pct == 40.0
        @test channels[1].churn_pct == 60.0

        kpis = Metrics.dashboard_kpis([cohort_a, cohort_b], retention)
        @test kpis.cohorts == 2
        @test kpis.total_signups == 200
        @test kpis.avg_week1 == 40.0
        @test kpis.horizon == 2

        empty = Metrics.dashboard_kpis(Models.Cohort[], Dict{Int,Dict{Int,Int}}())
        @test empty.cohorts == 0
        @test empty.avg_week1 === nothing
        @test empty.total_signups == 0
    end

    @testset "csv parsing" begin
        csv = """
        name,channel,signup_week,size,week_1,week_2,week_3
        June 2025,Content,2025-06-02,900,500,380,300
        June 2025 social,Social,2025-06-05,600,260,180,
        """
        (cohorts, errors, _warnings) = CSVImport.parse_cohorts(csv)
        @test isempty(errors)
        @test length(cohorts) == 2
        @test cohorts[1].weeks[1] == 500
        @test cohorts[1].weeks[3] == 300
        @test !haskey(cohorts[2].weeks, 3)
        @test cohorts[2].signup_week == "2025-06-02"   # Thursday snapped back to Monday

        # UTF-8 BOM + CRLF + shuffled column order are all tolerated
        messy = "\ufeffweek_1,size,channel,signup_week,name\r\n60,120,Referral,2025-07-09,Chaos tested\r\n"
        (from_messy, messy_errors, _) = CSVImport.parse_cohorts(messy)
        @test isempty(messy_errors)
        @test length(from_messy) == 1
        @test from_messy[1].weeks[1] == 60
        @test from_messy[1].size == 120

        missing_column = "name,channel,size\nx,Content,10\n"
        (_, missing_errors, _) = CSVImport.parse_cohorts(missing_column)
        @test !isempty(missing_errors)
        @test occursin("signup_week", missing_errors[1].message)

        # One bad row rejects the whole file so imports stay all-or-nothing
        invalid_row = "name,channel,signup_week,size,week_1\nok,Content,2025-07-07,100,60\nbad,Social,2025-07-07,0,10\n"
        (_, invalid_errors, _) = CSVImport.parse_cohorts(invalid_row)
        @test !isempty(invalid_errors)
        @test any(e -> occursin("`size`", e.message), invalid_errors)

        over_retained = "name,channel,signup_week,size,week_1\nx,Content,2025-07-07,100,500\n"
        (_, over_errors, _) = CSVImport.parse_cohorts(over_retained)
        @test any(e -> occursin("exceed the cohort size", e.message), over_errors)

        header_only = "name,channel,signup_week,size,week_1\n"
        (_, header_errors, _) = CSVImport.parse_cohorts(header_only)
        @test !isempty(header_errors)

        template = CSVImport.template_csv()
        (template_rows, template_errors, _) = CSVImport.parse_cohorts(template)
        @test isempty(template_errors)
        @test length(template_rows) == 3
    end

    @testset "data layer and ownership scoping" begin
        owner = Models.create_user("owner@example.com", "owner-password")
        @test owner.email == "owner@example.com"
        @test Models.find_user_by_login("owner@example.com").id == owner.id
        @test Models.find_user_by_login("OWNER") !== nothing
        @test Models.find_user_by_email("OWNER@example.com") !== nothing

        intruder = Models.create_user("intruder@example.com", "intruder-password")

        cohort_id = Models.create_cohort(owner.id; name = "Owned cohort", channel = "Content",
                                         signup_week = "2025-01-06", size = 500)
        Models.upsert_retention_week(cohort_id, 0, 500)
        Models.upsert_retention_week(cohort_id, 1, 250)

        @test Models.get_cohort(owner.id, cohort_id).name == "Owned cohort"
        @test Models.get_cohort(intruder.id, cohort_id) === nothing   # IDOR guard
        @test Models.retention_map(intruder.id, cohort_id) == Dict{Int,Int}()
        @test Models.retention_map(owner.id, cohort_id) == Dict(0 => 500, 1 => 250)

        # upsert is idempotent on (cohort, week)
        Models.upsert_retention_week(cohort_id, 1, 260)
        @test Models.retention_map(owner.id, cohort_id)[1] == 260

        Models.update_cohort(owner.id, cohort_id; name = "Renamed", channel = "Social",
                             signup_week = "2025-01-06", size = 400)
        @test Models.get_cohort(owner.id, cohort_id).name == "Renamed"
        @test Models.update_cohort(intruder.id, cohort_id; name = "hijack", channel = "Social",
                                   signup_week = "2025-01-06", size = 1) == 0
        @test Models.get_cohort(owner.id, cohort_id).name == "Renamed"

        @test Models.delete_cohort(intruder.id, cohort_id) == 0
        @test Models.delete_cohort(owner.id, cohort_id) == 1
        @test Models.get_cohort(owner.id, cohort_id) === nothing
        @test Models.retention_map(owner.id, cohort_id) == Dict{Int,Int}()
    end

    @testset "sessions" begin
        user = Models.create_user("session@example.com", "session-password")
        (token, csrf) = Models.create_session(user.id)
        (resolved_user, resolved_csrf) = Models.session_user(token)
        @test resolved_user.id == user.id
        @test resolved_csrf == csrf
        @test Models.session_user("not-a-token") === nothing
        @test Models.session_user(nothing) === nothing
        Models.destroy_session(token)
        @test Models.session_user(token) === nothing
    end

    @testset "seeded demo workspace" begin
        demo = Models.find_user_by_email(AppConfig.Demo.EMAIL)
        @test demo !== nothing
        @test demo.username == AppConfig.Demo.USERNAME
        credentials = DB.row("SELECT password_hash, password_salt FROM users WHERE id = ?", (demo.id,))
        @test Security.verify_password(AppConfig.Demo.PASSWORD, credentials[:password_hash],
                                       credentials[:password_salt])
        cohorts = Models.list_cohorts(demo.id)
        @test length(cohorts) >= 4
        @test length(unique([c.channel for c in cohorts])) >= 3
        @test all(c -> c.size > 0, cohorts)
        retention = Models.retention_for(demo.id)
        @test all(haskey(retention, c.id) for c in cohorts)
        # re-seeding must not duplicate anything
        before = length(cohorts)
        Seed.seed!()
        @test length(Models.list_cohorts(demo.id)) == before
    end

    @testset "http: auth and screens" begin
        ensure_server!()

        anonymous = get_page("/")
        @test anonymous.status == 302
        @test HTTP.header(anonymous, "Location") == "/login"

        @test get_page("/login").status == 200
        @test occursin("Demo account", String(get_page("/login").body))
        @test occursin("cenius@cenius.ai", String(get_page("/login").body))
        @test get_page("/signup").status == 200
        @test get_page("/health").status == 200

        wrong = post_form("/login", ["email" => AppConfig.Demo.EMAIL, "password" => "wrong-password"])
        @test wrong.status == 401
        @test session_cookie_from(wrong) === nothing
        @test occursin("did not match", String(wrong.body))

        (ok_response, cookie) = login(AppConfig.Demo.EMAIL, AppConfig.Demo.PASSWORD)
        @test ok_response.status == 302
        @test HTTP.header(ok_response, "Location") == "/"
        @test cookie !== nothing
        @test occursin("retainr_session=", cookie)
        @test occursin("HttpOnly", HTTP.header(ok_response, "Set-Cookie"))
        @test occursin("SameSite=Lax", HTTP.header(ok_response, "Set-Cookie"))

        dashboard = get_page("/"; cookie = cookie)
        @test dashboard.status == 200
        body = String(dashboard.body)
        @test occursin("Cohort overview", body)
        @test occursin("Average week-1 retention", body)
        @test occursin("Retention matrix", body)
        @test occursin("Churn by acquisition channel", body)
        @test !occursin("Stacktrace", body)
        @test !occursin("NaN", body)

        for path in ["/cohorts", "/cohorts/new", "/upload"]
            @test get_page(path; cookie = cookie).status == 200
        end

        cohorts = Models.list_cohorts(Models.find_user_by_email(AppConfig.Demo.EMAIL).id)
        detail = get_page("/cohorts/$(cohorts[1].id)"; cookie = cookie)
        @test detail.status == 200
        detail_body = String(detail.body)
        @test occursin("Retention curve", detail_body)
        @test occursin("<svg", detail_body)
        @test get_page("/cohorts/new"; cookie = cookie).status == 200
        @test get_page("/cohorts/999999"; cookie = cookie).status == 404
        @test get_page("/cohorts/not-a-number"; cookie = cookie).status == 404

        # static assets referenced by the page must exist at the path we advertised
        @test get_page("/css/app.css").status == 200
        @test get_page("/css/fonts.css").status == 200
        @test get_page("/js/app.js").status == 200
        @test get_page("/favicon.svg").status == 200
        @test HTTP.header(get_page("/css/app.css"), "Content-Type") |> x -> occursin("text/css", x)

        # security headers on an app response
        @test HTTP.header(dashboard, "X-Content-Type-Options") == "nosniff"
        @test HTTP.header(dashboard, "X-Frame-Options") == "DENY"
        @test occursin("default-src 'self'", HTTP.header(dashboard, "Content-Security-Policy"))

        # logout clears the session and the dashboard bounces back to sign-in
        new_form = String(get_page("/cohorts/new"; cookie = cookie).body)
        token = csrf_token(new_form)
        @test token !== nothing
        logout = post_form("/logout", ["_csrf" => token]; cookie = cookie)
        @test logout.status == 302
        @test get_page("/"; cookie = cookie).status == 302
    end

    @testset "http: create, read back and reload" begin
        ensure_server!()
        (_, cookie) = login(AppConfig.Demo.EMAIL, AppConfig.Demo.PASSWORD)
        form_html = String(get_page("/cohorts/new"; cookie = cookie).body)
        token = csrf_token(form_html)
        @test token !== nothing

        created = post_form("/cohorts", [
            "_csrf" => token, "name" => "April 2025 · Referral", "channel" => "Referral",
            "signup_week" => "2025-04-09", "size" => "500",
            "week_0" => "500", "week_1" => "300", "week_2" => "210",
            "week_3" => "", "week_4" => "", "week_5" => "", "week_6" => "",
            "week_7" => "", "week_8" => "",
        ]; cookie = cookie)
        @test created.status == 302
        location = HTTP.header(created, "Location")
        @test occursin("/cohorts/", location)

        detail = get_page(replace(location, "?notice=cohort-created" => ""); cookie = cookie)
        @test detail.status == 200
        @test occursin("April 2025 · Referral", String(detail.body))

        listing = String(get_page("/cohorts"; cookie = cookie).body)
        @test occursin("April 2025 · Referral", listing)

        # invalid input keeps the analyst on the form with inline errors, nothing saved
        before = length(Models.list_cohorts(Models.find_user_by_email(AppConfig.Demo.EMAIL).id))
        rejected = post_form("/cohorts", [
            "_csrf" => token, "name" => "Broken", "channel" => "Referral",
            "signup_week" => "2025-04-09", "size" => "0", "week_1" => "5",
        ]; cookie = cookie)
        @test rejected.status == 422
        @test occursin("must be at least 1", String(rejected.body))
        after = length(Models.list_cohorts(Models.find_user_by_email(AppConfig.Demo.EMAIL).id))
        @test after == before

        # CSRF is enforced on mutations
        no_csrf = post_form("/cohorts", [
            "_csrf" => "deadbeef", "name" => "Forged", "channel" => "Referral",
            "signup_week" => "2025-04-09", "size" => "10",
        ]; cookie = cookie)
        @test no_csrf.status == 302
        @test occursin("error=forbidden", HTTP.header(no_csrf, "Location"))
    end

    @testset "http: cross-workspace access is refused" begin
        ensure_server!()
        (_, owner_cookie) = login(AppConfig.Demo.EMAIL, AppConfig.Demo.PASSWORD)
        (_, other_cookie) = login(Seed.SECOND_ANALYST.email, Seed.SECOND_ANALYST.password)
        @test other_cookie !== nothing

        owner_id = Models.find_user_by_email(AppConfig.Demo.EMAIL).id
        owner_cohort = Models.list_cohorts(owner_id)[1]

        @test get_page("/cohorts/$(owner_cohort.id)"; cookie = other_cookie).status == 404
        @test get_page("/cohorts/$(owner_cohort.id)/edit"; cookie = other_cookie).status == 404

        other_form = String(get_page("/cohorts/new"; cookie = other_cookie).body)
        other_token = csrf_token(other_form)
        hijack = post_form("/cohorts/$(owner_cohort.id)/delete", ["_csrf" => other_token];
                           cookie = other_cookie)
        @test hijack.status == 404
        @test Models.get_cohort(owner_id, owner_cohort.id) !== nothing
    end

    @testset "http: csv upload preview and import" begin
        ensure_server!()
        (_, cookie) = login(AppConfig.Demo.EMAIL, AppConfig.Demo.PASSWORD)
        user_id = Models.find_user_by_email(AppConfig.Demo.EMAIL).id
        before = length(Models.list_cohorts(user_id))

        parsed = CSVImport.parse_cohorts("name,channel,signup_week,size,week_1,week_2\nUploaded cohort,Partner,2025-08-04,300,180,120\n")
        @test length(parsed[1]) == 1
        created = CSVImport.import_cohorts(user_id, parsed[1])
        @test created == 1
        @test length(Models.list_cohorts(user_id)) == before + 1
        imported = [c for c in Models.list_cohorts(user_id) if c.name == "Uploaded cohort"]
        @test length(imported) == 1
        @test Models.retention_map(user_id, imported[1].id) == Dict(1 => 180, 2 => 120)
        @test get_page("/cohorts/$(imported[1].id)"; cookie = cookie).status == 200
    end
end
