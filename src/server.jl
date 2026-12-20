"""
Boot sequence: prepare the datastore, seed when the workspace is empty, register
routes and hand control to the Genie server on 0.0.0.0.
"""
module Server

import Genie
import HTTP

using ..AppConfig
using ..Common
using ..CSVImport
using ..DB
using ..Models
using ..Routes
using ..Seed

using ..AuthPages
using ..CohortPages
using ..DashboardPage
using ..ErrorPage
using ..UploadPage

export boot

"Print a line and flush immediately so container logs are never empty."
function announce(message::AbstractString)
    println(message)
    flush(stdout)
    flush(stderr)
    nothing
end

"""
    warmup!()

Compile the page renderers before the socket opens. Rendering an empty workspace
touches every view without writing anything.
"""
function warmup!()
    try
        context = Common.PageContext(nothing, "warmup", "/", nothing, nothing)
        empty_retention = Dict{Int,Dict{Int,Int}}()
        AuthPages.login_page()
        AuthPages.signup_page()
        DashboardPage.dashboard_page(context, Models.Cohort[], empty_retention)
        CohortPages.cohorts_page(context, Models.Cohort[], empty_retention)
        UploadPage.upload_page(context, nothing)
        ErrorPage.not_found_page(context)
        CSVImport.template_csv()
    catch err
        @warn "Renderer warmup failed" exception = err
    end
    nothing
end

"""
    warm_requests!(port)

Hit our own HTTP endpoints once so the request pipeline is compiled before a real
visitor arrives — otherwise the first page load pays several seconds of JIT.
"""
function warm_requests!(port::Int; timeout::Real = 60)
    deadline = time() + timeout
    while time() < deadline
        healthy = try
            HTTP.get("http://127.0.0.1:$(port)/health"; status_exception = false,
                     request_timeout = 5).status == 200
        catch
            false
        end
        if healthy
            for path in ("/login", "/signup")
                try
                    HTTP.get("http://127.0.0.1:$(port)$(path)"; status_exception = false,
                             request_timeout = 60)
                catch err
                    @warn "Warmup request failed" path exception = err
                end
            end
            return nothing
        end
        sleep(0.25)
    end
    @warn "Server did not answer its own health probe within the warmup window"
    nothing
end

"""
    boot(; port, host)

Start Retainr. Creates/updates the SQLite schema, seeds the demo workspace when it
is empty (so a fresh clone is never a blank app), registers routes, warms the
request pipeline and then serves in the foreground.
"""
function boot(; port::Int = AppConfig.port(), host::AbstractString = AppConfig.host())
    AppConfig.load_dotenv!()
    cd(AppConfig.PROJECT_ROOT)

    Genie.config.server_document_root = AppConfig.public_root()
    Genie.config.server_handle_static_files = true
    Genie.config.server_signature = "Retainr"
    Genie.config.log_requests = true
    Genie.config.websockets_server = false
    Genie.config.run_as_server = true

    DB.handle()
    DB.ensure_schema()
    announce("[Retainr] database: $(AppConfig.db_path())")

    if AppConfig.seed_on_boot()
        Seed.seed!()
    end
    Routes.register!()
    warmup!()

    announce("[Retainr] listening on $(host):$(port) — sign in as $(AppConfig.Demo.EMAIL) / $(AppConfig.Demo.PASSWORD)")

    server_task = @async Genie.up(port, String(host); async = true)
    warm_requests!(port)
    announce("[Retainr] ready")

    wait(server_task)

    # HTTP.listen! runs its accept loop in its own task, so the main task must
    # stay alive for the process (and the listener) to keep running.
    while true
        sleep(3600)
    end
end

end
