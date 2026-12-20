"""
Shared page shell: document layout, top navigation, bento primitives and the
small formatting helpers every screen reuses.
"""
module Common

using Dates

using ..AppConfig
using ..Metrics
using ..Security

export PageContext, layout, esc_html, notice_banner, error_banner, auth_layout,
       stat_cell, card_header, empty_state, channel_options, CHANNEL_OPTIONS,
       fmt_int, fmt_pct, human_date, human_week, COHORT_WEEKS

"Weeks available in the cohort form (CSV import accepts up to week 52)."
const COHORT_WEEKS = 0:8

const CHANNEL_OPTIONS = [
    "Organic Search",
    "Paid Search",
    "Content",
    "Social",
    "Referral",
    "Product Hunt",
    "Partner",
]

const MONTH_ABBREVIATIONS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
                             "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

struct PageContext
    user::Any
    csrf::String
    active::String
    notice::Union{Nothing,String}
    error::Union{Nothing,String}
end

esc_html(value) = Security.escape_html(value)

fmt_int(value) = value === nothing ? "0" : Metrics.format_int(value)

fmt_pct(value) = Metrics.format_pct(value)

"Format an ISO date string as `Sep 2, 2024`; unknown shapes pass through escaped."
function human_date(value)
    value === nothing && return "—"
    text = String(value)
    length(text) >= 10 || return text
    parsed = tryparse(Date, text[1:10], dateformat"yyyy-mm-dd")
    parsed === nothing && return text
    "$(MONTH_ABBREVIATIONS[Dates.month(parsed)]) $(Dates.day(parsed)), $(Dates.year(parsed))"
end

"Format a cohort's signup week start as `Week of Sep 2`."
human_week(value) = "Week of " * human_date(value)

channel_options(selected::AbstractString = "") = join(
    ["<option value=\"$(esc_html(option))\"$(option == selected ? " selected" : "")>$(esc_html(option))</option>"
     for option in CHANNEL_OPTIONS], "\n")

nav_link(ctx::PageContext, path::AbstractString, label::AbstractString) = """
<a class="nav-link$(ctx.active == path ? " is-active" : "")" href="$(path)"$(ctx.active == path ? " aria-current=\"page\"" : "")>$(esc_html(label))</a>
"""

"Banner for a successful action."
notice_banner(ctx::PageContext) = ctx.notice === nothing ? "" : """
<div class="banner banner--notice" role="status">
  <span class="banner-icon" aria-hidden="true"></span>
  <p>$(esc_html(ctx.notice))</p>
</div>
"""

"Banner for a recoverable error, with an explicit retry affordance."
error_banner(ctx::PageContext) = ctx.error === nothing ? "" : """
<div class="banner banner--error" role="alert">
  <span class="banner-icon" aria-hidden="true">!</span>
  <p>$(esc_html(ctx.error))</p>
</div>
"""

"Top navigation shown on every authenticated screen."
function topbar(ctx::PageContext)
    signed_in = ctx.user === nothing ? "" : """
    <div class="topbar-user">
      <span class="topbar-identity" title="Signed in as $(esc_html(ctx.user.email))">$(esc_html(ctx.user.username))</span>
      <form method="post" action="/logout" class="inline-form">
        <input type="hidden" name="_csrf" value="$(esc_html(ctx.csrf))">
        <button type="submit" class="btn btn--ghost btn--sm">Sign out</button>
      </form>
    </div>
    """
    """
    <header class="topbar">
      <div class="topbar-inner">
        <a class="brand" href="/">
          <span class="brand-mark" aria-hidden="true">
            <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true"><rect x="1" y="13" width="5" height="10" rx="1.4"></rect><rect x="9" y="8" width="5" height="15" rx="1.4" opacity="0.72"></rect><rect x="17" y="3" width="5" height="20" rx="1.4" opacity="0.44"></rect></svg>
          </span>
          <span class="brand-text">Retainr<span class="brand-sub">Cohort Explorer</span></span>
        </a>
        <nav class="nav" aria-label="Main">
          $(nav_link(ctx, "/", "Dashboard"))
          $(nav_link(ctx, "/cohorts", "Cohorts"))
          $(nav_link(ctx, "/upload", "Import CSV"))
        </nav>
        <div class="topbar-actions">
          <a class="btn btn--primary btn--sm" href="/cohorts/new">New cohort</a>
          $(signed_in)
        </div>
      </div>
    </header>
    """
end

"""
    layout(; title, ctx, body, description)

Wrap `body` in the signed-in document shell.
"""
function layout(; title::AbstractString, ctx::PageContext, body::AbstractString,
                description::AbstractString = AppConfig.APP_TAGLINE)
    """
    <!DOCTYPE html>
    <html lang="en">
    <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <title>$(esc_html(title)) · $(esc_html(AppConfig.APP_NAME))</title>
      <meta name="description" content="$(esc_html(description))">
      <link rel="icon" href="/favicon.svg" type="image/svg+xml">
      <link rel="stylesheet" href="/css/fonts.css">
      <link rel="stylesheet" href="/css/app.css">
    </head>
    <body>
      <a class="skip-link" href="#main">Skip to main content</a>
      $(topbar(ctx))
      <main id="main" class="page">
        $(notice_banner(ctx))
        $(error_banner(ctx))
        $(body)
      </main>
      <footer class="site-footer">
        <p>Retainr Cohort Explorer — open-source cohort retention analysis. Your data stays in this deployment's SQLite file.</p>
      </footer>
      <script src="/js/app.js" defer></script>
    </body>
    </html>
    """
end

"Centered shell used by the sign-in and sign-up screens."
function auth_layout(; title::AbstractString, body::AbstractString)
    """
    <!DOCTYPE html>
    <html lang="en">
    <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <title>$(esc_html(title)) · $(esc_html(AppConfig.APP_NAME))</title>
      <meta name="description" content="$(esc_html(AppConfig.APP_TAGLINE))">
      <link rel="icon" href="/favicon.svg" type="image/svg+xml">
      <link rel="stylesheet" href="/css/fonts.css">
      <link rel="stylesheet" href="/css/app.css">
    </head>
    <body class="auth-body">
      <main id="main" class="auth-shell">
        $(body)
      </main>
      <script src="/js/app.js" defer></script>
    </body>
    </html>
    """
end

"Section header used above each dashboard panel."
card_header(title::AbstractString, meta::AbstractString = "", action::AbstractString = "") = """
<header class="card-head">
  <div class="card-head-main">
    <h2 class="card-title">$(esc_html(title))</h2>
    $(isempty(meta) ? "" : "<span class=\"card-meta\">$(esc_html(meta))</span>")
  </div>
  $(isempty(action) ? "" : "<div class=\"card-head-action\">$(action)</div>")
</header>
"""

"""
    stat_cell(; label, value, unit, delta, delta_tone, note, flag)

One KPI cell of the hero bento. `flag` renders the signature leader-line callout.
"""
function stat_cell(; label::AbstractString, value::AbstractString, unit::AbstractString = "",
                   delta::Union{Nothing,AbstractString} = nothing,
                   delta_tone::AbstractString = "neutral",
                   note::AbstractString = "", flag::AbstractString = "",
                   extra::AbstractString = "")
    delta_html = delta === nothing ? "" :
        "<span class=\"stat-delta stat-delta--$(delta_tone)\">$(esc_html(delta))</span>"
    flag_html = isempty(flag) ? "" : """
    <span class="metric-flag" aria-hidden="true">
      <span class="metric-flag-line"></span>
      <span class="metric-flag-chip">$(esc_html(flag))</span>
    </span>
    """
    """
    <div class="bento-cell stat">
      <p class="stat-label">$(esc_html(label))</p>
      <p class="stat-value">$(esc_html(value))$(isempty(unit) ? "" : "<span class=\"stat-unit\">$(esc_html(unit))</span>")</p>
      <div class="stat-foot">$(delta_html)$(isempty(note) ? "" : "<span class=\"stat-note\">$(esc_html(note))</span>")</div>
      $(extra)
      $(flag_html)
    </div>
    """
end

"Empty state with a reason and a concrete action."
empty_state(title::AbstractString, message::AbstractString, action_html::AbstractString = "") = """
<div class="empty">
  <p class="empty-title">$(esc_html(title))</p>
  <p class="empty-body">$(esc_html(message))</p>
  $(action_html)
</div>
"""

end
