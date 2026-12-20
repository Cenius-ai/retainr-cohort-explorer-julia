"""
HTTP glue: cookies, sessions, CSRF checks, security headers and the small set of
response builders every handler returns.

Handlers return concrete `HTTP.Response` objects so that security headers and
`Set-Cookie` are always under our control.
"""
module Web

import HTTP
import Genie
import Genie.Requests
import Genie.Input
import Genie.Router

using ..Common
using ..Models
using ..Security

export SESSION_COOKIE, request, cookie_value, session_token, form_fields, uploaded_files,
       html_response, text_response, redirect_to, session_cookie, clear_session_cookie,
       page_context, query_param, valid_csrf, flash_from_query, path_param

const SESSION_COOKIE = "retainr_session"

"CSP keeps every asset same-origin; no inline script or style is shipped."
const SECURITY_HEADERS = [
    "X-Content-Type-Options" => "nosniff",
    "X-Frame-Options" => "DENY",
    "Referrer-Policy" => "strict-origin-when-cross-origin",
    "Content-Security-Policy" =>
        "default-src 'self'; img-src 'self' data:; style-src 'self'; script-src 'self'; " *
        "font-src 'self'; connect-src 'self'; form-action 'self'; base-uri 'none'; frame-ancestors 'none'",
]

"The current HTTP request."
request() = Genie.Requests.request()

path_param(name::AbstractString, default = nothing) = Genie.Router.params(Symbol(name), default)

"Read one cookie value out of the raw `Cookie` header."
function cookie_value(name::AbstractString)
    raw = HTTP.header(request(), "Cookie", "")
    isempty(raw) && return nothing
    for part in split(raw, ';')
        pieces = split(strip(part), '=')
        length(pieces) >= 2 || continue
        String(strip(pieces[1])) == name || continue
        return String(strip(join(pieces[2:end], '=')))
    end
    nothing
end

session_token() = cookie_value(SESSION_COOKIE)

"Parse the submitted form body into `Dict{String,Any}`."
function form_fields()
    collected = Dict{String,Any}()
    parsed = Genie.Router.params()
    haskey(parsed, Genie.Router.PARAMS_POST_KEY) || return collected
    for (key, value) in parsed[Genie.Router.PARAMS_POST_KEY]
        collected[String(key)] = value
    end
    collected
end

"Uploaded files keyed by form field name."
function uploaded_files()
    files = Genie.Requests.filespayload()
    Dict{String,Input.HttpFile}(String(key) => value for (key, value) in files)
end

"Build an HTML response with the site's security headers."
function html_response(body::AbstractString; status::Int = 200, cookies::Vector{String} = String[])
    headers = vcat(["Content-Type" => "text/html; charset=utf-8"], SECURITY_HEADERS,
                   ["Cache-Control" => "no-store"],
                   ["Set-Cookie" => cookie for cookie in cookies])
    HTTP.Response(status, HTTP.Headers(headers), body = String(body))
end

"Plain-text response (CSV template download, health probe)."
function text_response(body::AbstractString; status::Int = 200, content_type::AbstractString = "text/plain; charset=utf-8",
                       extra_headers::Vector{Pair{String,String}} = Pair{String,String}[])
    headers = vcat(["Content-Type" => content_type], SECURITY_HEADERS,
                   ["Cache-Control" => "no-store"], extra_headers)
    HTTP.Response(status, HTTP.Headers(headers), body = String(body))
end

"302 redirect, optionally setting or clearing the session cookie."
function redirect_to(location::AbstractString; cookies::Vector{String} = String[], status::Int = 302)
    headers = vcat(["Location" => String(location), "Content-Type" => "text/html; charset=utf-8"],
                   SECURITY_HEADERS, ["Set-Cookie" => cookie for cookie in cookies])
    HTTP.Response(status, HTTP.Headers(headers), body = "")
end

"Session cookie attributes: HttpOnly + SameSite=Lax, Secure env-gated for HTTPS deploys."
function session_cookie(token::AbstractString)
    secure = lowercase(get(ENV, "RETAINR_COOKIE_SECURE", "false")) == "true" ? "; Secure" : ""
    "$(SESSION_COOKIE)=$(token); Path=/; HttpOnly; SameSite=Lax; Max-Age=$(60 * 60 * 24 * 7)$(secure)"
end

clear_session_cookie() = "$(SESSION_COOKIE)=; Path=/; HttpOnly; SameSite=Lax; Max-Age=0"

"""
    page_context(active; notice, error)

Resolve the signed-in user for this request, or `nothing` when the session cookie
is missing/expired/forged.
"""
function page_context(active::AbstractString; notice = nothing, error = nothing)
    resolved = Models.session_user(session_token())
    resolved === nothing && return nothing
    user, csrf = resolved
    Common.PageContext(user, csrf, active, notice, error)
end

"First value of a query-string parameter."
function query_param(name::AbstractString, default = nothing)
    target = request().target
    index = findfirst('?', target)
    index === nothing && return default
    for pair in split(target[index+1:end], '&')
        pieces = split(pair, '=')
        length(pieces) >= 2 || continue
        key = HTTP.URIs.unescapeuri(replace(pieces[1], '+' => ' '))
        key == name || continue
        return HTTP.URIs.unescapeuri(replace(join(pieces[2:end], '='), '+' => ' '))
    end
    default
end

"Constant-time CSRF check against the token bound to the session."
function valid_csrf(fields, csrf::AbstractString)
    submitted = fields isa AbstractDict ? get(fields, "_csrf", "") : ""
    submitted isa AbstractVector && (submitted = isempty(submitted) ? "" : submitted[1])
    isempty(String(submitted)) && return false
    Security.constant_time_equals(String(submitted), String(csrf))
end

const FLASH_MESSAGES = Dict(
    "cohort-created" => "Cohort created.",
    "cohort-updated" => "Cohort updated.",
    "cohort-deleted" => "Cohort deleted.",
    "imported" => "Cohorts imported.",
    "signed-in" => "Welcome back.",
    "signed-up" => "Workspace created — add your first cohort.",
    "signed-out" => "You have been signed out.",
)

"""
    flash_from_query()

Translate `?notice=<code>` / `?error=<code>` into human sentences. Only codes we
know are rendered, so the query string can never inject arbitrary copy.
"""
function flash_from_query()
    notice_code = query_param("notice", nothing)
    error_code = query_param("error", nothing)
    notice = notice_code === nothing ? nothing : get(FLASH_MESSAGES, String(notice_code), nothing)
    error = if error_code === nothing
        nothing
    elseif String(error_code) == "forbidden"
        "That request could not be verified. Reload the page and try again."
    elseif String(error_code) == "not-found"
        "We could not find that cohort in your workspace."
    else
        nothing
    end
    (notice, error)
end

end
