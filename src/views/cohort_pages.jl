"""
Cohort list, cohort detail (with the retention curve) and the create/edit form.
"""
module CohortPages

using ..Metrics
using ..Charts
using ..Models
using ..Common

export cohorts_page, cohort_show_page, cohort_form_page

"Breadcrumb back-link used by every cohort sub-screen."
back_link(label::AbstractString, href::AbstractString) =
    "<a class=\"back-link\" href=\"$(esc_html(href))\">&larr; $(esc_html(label))</a>"

function channel_filter_bar(active::AbstractString, channels::Vector{String}, total::Int)
    isempty(channels) && return ""
    links = ["<a class=\"chip$(isempty(active) ? " is-active" : "")\" href=\"/cohorts\">All ($(total))</a>"]
    for channel in channels
        is_active = active == channel
        href = "/cohorts?channel=" * replace(channel, " " => "%20")
        push!(links, "<a class=\"chip$(is_active ? " is-active" : "")\" href=\"$(esc_html(href))\">$(esc_html(channel))</a>")
    end
    "<nav class=\"chip-bar\" aria-label=\"Filter cohorts by channel\">$(join(links, ""))</nav>"
end

function cohort_rows(cohorts::Vector{Cohort}, retention::Dict{Int,Dict{Int,Int}})
    rows = String[]
    for cohort in cohorts
        weeks = get(retention, cohort.id, Dict{Int,Int}())
        week1 = haskey(weeks, 1) ? percent(weeks[1], cohort.size) : nothing
        week4 = haskey(weeks, 4) ? percent(weeks[4], cohort.size) : nothing
        final_week = isempty(weeks) ? nothing : maximum(keys(weeks))
        final_pct = final_week === nothing ? nothing : percent(weeks[final_week], cohort.size)
        churn = week1 === nothing ? nothing : 100.0 - week1
        latest = final_week === nothing ? "—" : "W$(final_week) · $(fmt_pct(final_pct))"
        churn_text = churn === nothing ? "—" : string(round(churn, digits = 1), "%")
        push!(rows, """
        <tr>
          <th scope="row" class="row-head">
            <a href="/cohorts/$(cohort.id)">$(esc_html(cohort.name))</a>
            <span class="row-sub">$(esc_html(human_week(cohort.signup_week)))</span>
          </th>
          <td><span class="pill">$(esc_html(cohort.channel))</span></td>
          <td class="num">$(fmt_int(cohort.size))</td>
          <td class="num">$(fmt_pct(week1))</td>
          <td class="num">$(fmt_pct(week4))</td>
          <td class="num nowrap">$(latest)</td>
          <td class="num$(churn !== nothing && churn > 60 ? " num--warn" : "")">$(churn_text)</td>
          <td class="num row-actions">
            <a class="btn btn--ghost btn--xs" href="/cohorts/$(cohort.id)">Open</a>
            <a class="btn btn--ghost btn--xs" href="/cohorts/$(cohort.id)/edit">Edit</a>
          </td>
        </tr>
        """)
    end
    join(rows, "\n")
end

"""
    cohorts_page(ctx, cohorts, retention; active_channel, all_channels)

Dense table of every cohort in the workspace.
"""
function cohorts_page(ctx::PageContext, cohorts::Vector{Cohort},
                      retention::Dict{Int,Dict{Int,Int}};
                      active_channel::AbstractString = "", all_channels::Vector{String} = String[])
    body = """
    <div class="page-head">
      <div>
        <h1>Cohorts</h1>
        <p class="page-sub">Every signup week you are tracking, with its week-1 and week-4 retention.</p>
      </div>
      <div class="page-actions">
        <a class="btn btn--primary" href="/cohorts/new">New cohort</a>
        <a class="btn btn--ghost" href="/upload">Import CSV</a>
      </div>
    </div>
    $(channel_filter_bar(active_channel, all_channels, length(all_channels)))
    """

    if isempty(cohorts)
        empty_title = isempty(active_channel) ? "No cohorts yet" : "No cohorts in $(active_channel)"
        empty_copy = isempty(active_channel) ?
            "Create a cohort or import a CSV to populate the retention matrix." :
            "Pick another channel, or add a cohort to this one."
        body *= """
        <section class="card">
          $(Common.empty_state(empty_title, empty_copy, "<div class=\"empty-actions\"><a class=\"btn btn--primary\" href=\"/cohorts/new\">New cohort</a><a class=\"btn btn--ghost\" href=\"/upload\">Import CSV</a></div>"))
        </section>
        """
        return Common.layout(title = "Cohorts", ctx = ctx, body = body)
    end

    body *= """
    <section class="card">
      <div class="table-scroll">
        <table class="data-table">
          <caption class="sr-only">All cohorts with signup size, week-1 and week-4 retention.</caption>
          <thead>
            <tr>
              <th scope="col" class="row-head">Cohort</th>
              <th scope="col">Channel</th>
              <th scope="col" class="num">Size</th>
              <th scope="col" class="num">W1</th>
              <th scope="col" class="num">W4</th>
              <th scope="col" class="num">Latest</th>
              <th scope="col" class="num">W1 churn</th>
              <th scope="col" class="num">Actions</th>
            </tr>
          </thead>
          <tbody>
            $(cohort_rows(cohorts, retention))
          </tbody>
        </table>
      </div>
    </section>
    """

    Common.layout(title = "Cohorts", ctx = ctx, body = body,
                  description = "All signup cohorts with week-1 and week-4 retention.")
end

"Small stat used in the cohort detail side panel."
side_stat(label::AbstractString, value::AbstractString, note::AbstractString = "") = """
<div class="side-stat">
  <p class="side-stat-label">$(esc_html(label))</p>
  <p class="side-stat-value">$(esc_html(value))</p>
  $(isempty(note) ? "" : "<p class=\"side-stat-note\">$(esc_html(note))</p>")
</div>
"""

function weekly_rows(cohort::Cohort, weeks::Dict{Int,Int})
    isempty(weeks) && return ""
    rows = String[]
    previous = nothing
    for week in sort(collect(keys(weeks)))
        retained = weeks[week]
        pct = percent(retained, cohort.size)
        change = previous === nothing ? "baseline" :
            string(retained - previous >= 0 ? "+" : "",
                   round(Int, 100.0 * (retained - previous) / max(previous, 1)), "%")
        push!(rows, """
        <tr>
          <th scope="row" class="row-head">Week $(week)</th>
          <td class="num">$(fmt_int(retained))</td>
          <td class="num">$(fmt_pct(pct))</td>
          <td class="num row-sub">$(change)</td>
        </tr>
        """)
        previous = retained
    end
    """
    <div class="table-scroll">
      <table class="data-table compact">
        <caption class="sr-only">Retained users and retention percentage for each recorded week.</caption>
        <thead>
          <tr><th scope="col" class="row-head">Week</th><th scope="col" class="num">Retained</th><th scope="col" class="num">% of cohort</th><th scope="col" class="num">WoW change</th></tr>
        </thead>
        <tbody>
          $(join(rows, "\n"))
        </tbody>
      </table>
    </div>
    """
end

"""
    cohort_show_page(ctx, cohort, weeks)

Cohort detail: summary, retention curve, and the underlying weekly table.
"""
function cohort_show_page(ctx::PageContext, cohort::Cohort, weeks::Dict{Int,Int})
    points = retention_curve(cohort, weeks)
    week1 = haskey(weeks, 1) ? percent(weeks[1], cohort.size) : nothing
    week4 = haskey(weeks, 4) ? percent(weeks[4], cohort.size) : nothing
    final_week = isempty(weeks) ? nothing : maximum(keys(weeks))
    final_pct = final_week === nothing ? nothing : percent(weeks[final_week], cohort.size)
    churn = week1 === nothing ? nothing : 100.0 - week1

    edit_href = "/cohorts/$(cohort.id)/edit"

    chart_html = isempty(points) ? Common.empty_state(
            "No retention weeks recorded",
            "This cohort has a size of $(fmt_int(cohort.size)) but no weekly retained-user counts yet. Edit the cohort to add weeks 0–8.",
            "<a class=\"btn btn--primary btn--sm\" href=\"$(edit_href)\">Add retention weeks</a>") : """
      <figure class="chart-figure">
        $(Charts.retention_curve_svg(points, title = "Retention curve for $(cohort.name)"))
        <figcaption class="chart-legend">
          <span class="legend-swatch" aria-hidden="true"></span>
          <span class="legend-label"><strong>$(esc_html(cohort.name))</strong> · $(esc_html(cohort.channel)) · $(esc_html(human_week(cohort.signup_week)))</span>
        </figcaption>
      </figure>
      """

    confirm_message = "Delete &quot;$(esc_html(cohort.name))&quot; and all of its retention weeks? This cannot be undone."
    delete_form = """
    <form method="post" action="/cohorts/$(cohort.id)/delete" class="inline-form" data-confirm="$(confirm_message)">
      <input type="hidden" name="_csrf" value="$(esc_html(ctx.csrf))">
      <button type="submit" class="btn btn--danger btn--sm">Delete cohort</button>
    </form>
    """

    summary_html = side_stat("Week-1 retention", fmt_pct(week1),
                             week1 === nothing ? "not recorded" : "$(fmt_int(weeks[1])) users") *
        side_stat("Week-4 retention", fmt_pct(week4),
                  week4 === nothing ? "not recorded" : "$(fmt_int(weeks[4])) users") *
        side_stat("Latest week", final_week === nothing ? "—" : "W$(final_week) · $(fmt_pct(final_pct))",
                  "furthest recorded") *
        side_stat("Week-1 churn", churn === nothing ? "—" : string(round(churn, digits = 1), "%"),
                  "100% minus week-1 retention")

    weekly_html = isempty(weeks) ?
        Common.empty_state("Nothing recorded yet", "Add weekly retained-user counts to render this table.",
            "<a class=\"btn btn--ghost btn--sm\" href=\"$(edit_href)\">Edit cohort</a>") :
        weekly_rows(cohort, weeks)

    body = """
    $(back_link("All cohorts", "/cohorts"))
    <div class="page-head page-head--detail">
      <div>
        <h1>$(esc_html(cohort.name))</h1>
        <p class="page-sub">
          <span class="pill">$(esc_html(cohort.channel))</span>
          <span class="page-sub-sep">·</span>
          $(esc_html(human_week(cohort.signup_week)))
          <span class="page-sub-sep">·</span>
          $(fmt_int(cohort.size)) users at signup
        </p>
      </div>
      <div class="page-actions">
        <a class="btn btn--ghost" href="$(edit_href)">Edit</a>
        $(delete_form)
      </div>
    </div>

    <div class="panel-grid">
      <section class="card card--chart">
        $(Common.card_header("Retention curve", isempty(points) ? "no weeks yet" : "$(length(points)) weeks recorded"))
        $(chart_html)
      </section>
      <section class="card card--side">
        $(Common.card_header("Summary", "week 1 baseline"))
        $(summary_html)
      </section>
    </div>

    <section class="card">
      $(Common.card_header("Weekly values", "$(fmt_int(cohort.size)) users at signup"))
      $(weekly_html)
    </section>
    """

    Common.layout(title = cohort.name, ctx = ctx, body = body,
                  description = "Retention curve and weekly values for $(cohort.name).")
end

function week_inputs(form_weeks, errors)
    inputs = String[]
    for week in COHORT_WEEKS
        value = get(form_weeks, week, "")
        key = Symbol("week_$(week)")
        error_html = (errors !== nothing && haskey(errors, key)) ?
            "<p class=\"field-error\" id=\"week-$(week)-error\">$(esc_html(errors[key]))</p>" : ""
        hint = week == 0 ? "<p class=\"field-hint\">Defaults to the cohort size.</p>" : ""
        push!(inputs, """
        <div class="field field--week">
          <label for="week-$(week)">Week $(week)</label>
          <input type="number" id="week-$(week)" name="week_$(week)" value="$(esc_html(value))"
                 min="0" step="1" inputmode="numeric" placeholder="—"
                 aria-describedby="week-$(week)-error">
          $(error_html)$(hint)
        </div>
        """)
    end
    join(inputs, "\n")
end

function field_block(; id::AbstractString, label::AbstractString, input_html::AbstractString,
                     error_html::AbstractString = "", hint::AbstractString = "")
    """
    <div class="field">
      <label for="$(esc_html(id))">$(esc_html(label))</label>
      $(input_html)
      $(isempty(hint) ? "" : "<p class=\"field-hint\">$(esc_html(hint))</p>")
      $(error_html)
    </div>
    """
end

error_html_for(errors, field::Symbol, input_id::AbstractString = "") =
    (errors !== nothing && haskey(errors, field)) ?
        "<p class=\"field-error\" id=\"$(esc_html(input_id))-error\">$(esc_html(errors[field]))</p>" : ""

"""
    cohort_form_page(ctx, cohort, values; mode)

Create (`mode = :new`) or edit (`mode = :edit`) form with the weekly retained
inputs. Field errors are rendered next to the field that failed.
"""
function cohort_form_page(ctx::PageContext, cohort, values::Dict{Symbol,Any},
                          errors = nothing; mode::Symbol = :new)
    is_edit = mode == :edit
    action = is_edit ? "/cohorts/$(cohort.id)" : "/cohorts"
    title = is_edit ? "Edit cohort" : "New cohort"
    submit_label = is_edit ? "Save changes" : "Create cohort"
    cancel_href = is_edit ? "/cohorts/$(cohort.id)" : "/cohorts"
    back = is_edit ? back_link("Back to " * cohort.name, cancel_href) : back_link("Dashboard", "/")
    heading = is_edit ? "Edit cohort" : "New cohort"
    subcopy = is_edit ?
        "Update this cohort — saving overwrites the stored weekly values." :
        "Record one signup week: its size and the users still active each week after."

    name_value = esc_html(get(values, :name, ""))
    size_value = esc_html(get(values, :size, ""))
    week_value = esc_html(get(values, :signup_week, ""))
    channel_value = String(get(values, :channel, "Organic Search"))

    name_input = "<input type=\"text\" id=\"name\" name=\"name\" value=\"$(name_value)\" maxlength=\"80\" required placeholder=\"September 2024 · Organic\" aria-describedby=\"name-error\">"
    channel_input = "<select id=\"channel\" name=\"channel\" required aria-describedby=\"channel-error\">$(channel_options(channel_value))</select>"
    week_input = "<input type=\"date\" id=\"signup_week\" name=\"signup_week\" value=\"$(week_value)\" required aria-describedby=\"signup_week-error\">"
    size_input = "<input type=\"number\" id=\"size\" name=\"size\" value=\"$(size_value)\" min=\"1\" step=\"1\" inputmode=\"numeric\" required placeholder=\"1200\" aria-describedby=\"size-error\">"

    body = """
    $(back)
    <div class="page-head">
      <div>
        <h1>$(esc_html(heading))</h1>
        <p class="page-sub">$(esc_html(subcopy))</p>
      </div>
      <div class="page-actions">
        <a class="btn btn--ghost" href="$(esc_html(cancel_href))">Cancel</a>
      </div>
    </div>

    <form method="post" action="$(esc_html(action))" class="form form--cohort" novalidate>
      <input type="hidden" name="_csrf" value="$(esc_html(ctx.csrf))">
      <div class="form-grid">
        <section class="card">
          $(Common.card_header("Cohort details"))
          <div class="field-grid">
            $(field_block(id = "name", label = "Cohort name", input_html = name_input, error_html = error_html_for(errors, :name, "name")))
            $(field_block(id = "channel", label = "Acquisition channel", input_html = channel_input, error_html = error_html_for(errors, :channel, "channel")))
            $(field_block(id = "signup_week", label = "Signup week", input_html = week_input, error_html = error_html_for(errors, :signup_week, "signup_week"), hint = "Any date in that week — stored as its Monday."))
            $(field_block(id = "size", label = "Cohort size (signups)", input_html = size_input, error_html = error_html_for(errors, :size, "size"), hint = "Total users who signed up in this week."))
          </div>
        </section>

        <section class="card">
          $(Common.card_header("Retained users by week", "leave a week blank to skip it"))
          <div class="week-grid">
            $(week_inputs(get(values, :weeks, Dict{Int,String}()), errors))
          </div>
        </section>
      </div>

      <div class="form-actions">
        <button type="submit" class="btn btn--primary" data-busy-label="Saving…">$(submit_label)</button>
        <a class="btn btn--ghost" href="$(esc_html(cancel_href))">Cancel</a>
      </div>
    </form>
    """

    Common.layout(title = title, ctx = ctx, body = body,
                  description = "Record a signup cohort and its weekly retained users.")
end

end
