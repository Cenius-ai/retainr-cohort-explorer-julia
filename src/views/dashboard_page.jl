"""
Dashboard: KPI bento, cross-cohort retention matrix, channel churn and the
recent-cohort table.
"""
module DashboardPage

using ..Metrics
using ..Charts
using ..Models
using ..Common

export dashboard_page, matrix_heat_class

"Heat bucket for a matrix cell — drives the CSS tint, never an inline style."
function matrix_heat_class(pct)
    pct === nothing && return "cell--nodata"
    pct >= 90 && return "heat-5"
    pct >= 70 && return "heat-4"
    pct >= 50 && return "heat-3"
    pct >= 30 && return "heat-2"
    "heat-1"
end

"Mean retention per week across all cohorts — feeds the anchor sparkline."
function average_series(rows::Vector{MatrixRow}, max_week::Int)
    values = Float64[]
    for week in 0:max_week
        collected = [row.cells[week + 1].pct for row in rows if row.cells[week + 1].pct !== nothing]
        isempty(collected) || push!(values, sum(collected) / length(collected))
    end
    values
end

function retention_matrix_section(rows::Vector{MatrixRow}, max_week::Int)
    header_cells = join(["<th scope=\"col\" class=\"num\">W$(week)</th>" for week in 0:max_week])
    body_rows = String[]
    for row in rows
        cells = String[]
        for week in 0:max_week
            cell = row.cells[week + 1]
            push!(cells, "<td class=\"num $(matrix_heat_class(cell.pct))\">$(fmt_pct(cell.pct))</td>")
        end
        push!(body_rows, """
        <tr>
          <th scope="row" class="row-head">
            <a href="/cohorts/$(row.cohort.id)">$(esc_html(row.cohort.name))</a>
            <span class="row-sub">$(esc_html(row.cohort.channel))</span>
          </th>
          <td class="num row-size">$(fmt_int(row.size))</td>
          $(join(cells, ""))
        </tr>
        """)
    end
    """
    <div class="table-scroll">
      <table class="data-table matrix-table">
        <caption class="sr-only">Retention matrix: one row per cohort, one column per week since signup.</caption>
        <thead>
          <tr>
            <th scope="col" class="row-head">Cohort</th>
            <th scope="col" class="num">Size</th>
            $(header_cells)
          </tr>
        </thead>
        <tbody>
          $(join(body_rows, "\n"))
        </tbody>
      </table>
    </div>
    """
end

function churn_section(channels::Vector{ChannelRow})
    if isempty(channels)
        return Common.empty_state("No channel data yet",
            "Add a cohort to a channel and its weighted week-1 churn appears here.",
            "<a class=\"btn btn--ghost btn--sm\" href=\"/cohorts/new\">Create a cohort</a>")
    end
    rows_html = join(["""
      <tr>
        <th scope="row" class="row-head">
          <span class="channel-dot channel-dot--$(min(4, mod1(index, 4)))" aria-hidden="true"></span>
          $(esc_html(row.channel))
        </th>
        <td class="num">$(row.cohorts)</td>
        <td class="num">$(fmt_int(row.size))</td>
        <td class="num">$(string(round(row.churn_pct, digits = 1), "%"))</td>
      </tr>
      """ for (index, row) in enumerate(channels)], "\n")
    """
    $(Charts.churn_bars_svg(channels))
    <div class="table-scroll">
      <table class="data-table compact">
        <caption class="sr-only">Weighted week-1 churn by acquisition channel.</caption>
        <thead>
          <tr><th scope="col" class="row-head">Channel</th><th scope="col" class="num">Cohorts</th><th scope="col" class="num">Signups</th><th scope="col" class="num">W1 churn</th></tr>
        </thead>
        <tbody>
          $(rows_html)
        </tbody>
      </table>
    </div>
    """
end

function recent_table(cohorts::Vector{Cohort}, retention::Dict{Int,Dict{Int,Int}})
    recent = cohort_slice(cohorts, 6)
    rows_html = String[]
    for cohort in recent
        weeks = get(retention, cohort.id, Dict{Int,Int}())
        week1 = haskey(weeks, 1) ? percent(weeks[1], cohort.size) : nothing
        week4 = haskey(weeks, 4) ? percent(weeks[4], cohort.size) : nothing
        push!(rows_html, """
        <tr>
          <th scope="row" class="row-head"><a href="/cohorts/$(cohort.id)">$(esc_html(cohort.name))</a></th>
          <td>$(esc_html(cohort.channel))</td>
          <td class="nowrap">$(esc_html(human_week(cohort.signup_week)))</td>
          <td class="num">$(fmt_int(cohort.size))</td>
          <td class="num">$(fmt_pct(week1))</td>
          <td class="num">$(fmt_pct(week4))</td>
          <td class="num row-actions"><a class="btn btn--ghost btn--xs" href="/cohorts/$(cohort.id)">Open</a></td>
        </tr>
        """)
    end
    """
    <div class="table-scroll">
      <table class="data-table">
        <caption class="sr-only">Most recent cohorts in this workspace.</caption>
        <thead>
          <tr>
            <th scope="col" class="row-head">Cohort</th>
            <th scope="col">Channel</th>
            <th scope="col">Signup week</th>
            <th scope="col" class="num">Size</th>
            <th scope="col" class="num">W1</th>
            <th scope="col" class="num">W4</th>
            <th scope="col" class="num">Actions</th>
          </tr>
        </thead>
        <tbody>
          $(join(rows_html, "\n"))
        </tbody>
      </table>
    </div>
    """
end

cohort_slice(cohorts::Vector{Cohort}, limit::Int) = length(cohorts) <= limit ? cohorts : cohorts[1:limit]

"""
    dashboard_page(ctx, cohorts, retention)

Render the signed-in dashboard. Handles the empty workspace explicitly.
"""
function dashboard_page(ctx::PageContext, cohorts::Vector{Cohort}, retention::Dict{Int,Dict{Int,Int}})
    kpis = dashboard_kpis(cohorts, retention)

    if isempty(cohorts)
        body = """
        <div class="page-head">
          <div>
            <h1>Cohort overview</h1>
            <p class="page-sub">No cohorts yet — create one by hand or import your first CSV.</p>
          </div>
          <div class="page-actions">
            <a class="btn btn--primary" href="/cohorts/new">New cohort</a>
            <a class="btn btn--ghost" href="/upload">Import CSV</a>
          </div>
        </div>
        <section class="card">
          $(Common.empty_state("Your workspace is empty",
              "A cohort is one signup week: give it a size and the users still active each week after. Retainr turns those numbers into a retention matrix, per-cohort curves and channel churn.",
              "<div class=\"empty-actions\"><a class=\"btn btn--primary\" href=\"/cohorts/new\">Create your first cohort</a><a class=\"btn btn--ghost\" href=\"/upload\">Import a CSV</a></div>"))
        </section>
        """
        return Common.layout(title = "Dashboard", ctx = ctx, body = body)
    end

    (matrix_rows, max_week) = retention_matrix(cohorts, retention)
    channels = channel_churn(cohorts, retention)
    series = average_series(matrix_rows, max_week)
    sparkline = isempty(series) ? "" : Charts.sparkline_svg(series)
    # Churn grows between week 1 and week 4 by exactly the retention it loses.
    churn_drift = (kpis.avg_week1 === nothing || kpis.avg_week4 === nothing) ? nothing :
        kpis.avg_week1 - kpis.avg_week4

    anchor = """
    <div class="bento-cell bento-cell--anchor stat stat--accent">
      <p class="stat-label">Average week-1 retention</p>
      <p class="stat-value stat-value--hero">$(fmt_pct(kpis.avg_week1))</p>
      <p class="stat-caption">of $(fmt_int(kpis.total_signups)) signups across $(kpis.cohorts) cohorts</p>
      <div class="anchor-spark">$(sparkline)</div>
      <span class="metric-flag" aria-hidden="true">
        <span class="metric-flag-line"></span>
        <span class="metric-flag-chip">WEEK 1</span>
      </span>
    </div>
    """

    cells = [
        Common.stat_cell(label = "Cohorts tracked", value = string(kpis.cohorts),
                         note = "Weeks 0–$(kpis.horizon)", flag = "HORIZON"),
        Common.stat_cell(label = "Total signups", value = fmt_int(kpis.total_signups),
                         note = "$(kpis.channels) channels"),
        Common.stat_cell(label = "Week-1 churn", value = fmt_pct(kpis.week1_churn),
                         delta = churn_drift === nothing ? nothing :
                                 string("+", round(churn_drift, digits = 1), " pts by W4"),
                         delta_tone = "warn",
                         note = "weighted"),
        Common.stat_cell(label = "Healthiest channel", value = kpis.best_channel === nothing ? "—" : kpis.best_channel,
                         note = "lowest W1 churn", flag = "BEST"),
    ]

    body = """
    <div class="page-head">
      <div>
        <h1>Cohort overview</h1>
        <p class="page-sub">$(kpis.cohorts) cohorts · $(fmt_int(kpis.total_signups)) signups · $(kpis.channels) acquisition channels · horizon W$(kpis.horizon)</p>
      </div>
      <div class="page-actions">
        <a class="btn btn--primary" href="/cohorts/new">New cohort</a>
        <a class="btn btn--ghost" href="/upload">Import CSV</a>
      </div>
    </div>

    <section class="bento" aria-label="Key retention metrics">
      $(anchor)
      $(join(cells, "\n"))
    </section>

    <div class="panel-grid">
      <section class="card card--matrix">
        $(Common.card_header("Retention matrix", "Week 0 = 100% of cohort size",
            "<a class=\"link-sm\" href=\"/cohorts\">View all cohorts</a>"))
        $(retention_matrix_section(matrix_rows, max_week))
      </section>
      <section class="card card--churn">
        $(Common.card_header("Churn by acquisition channel", "weighted on week 1"))
        $(churn_section(channels))
      </section>
    </div>

    <section class="card">
      $(Common.card_header("Recent cohorts", "", "<a class=\"link-sm\" href=\"/cohorts\">All cohorts</a>"))
      $(recent_table(cohorts, retention))
    </section>
    """

    Common.layout(title = "Dashboard", ctx = ctx, body = body,
                  description = "Cohort retention matrix, week-1 churn by acquisition channel and recent cohorts.")
end

end
