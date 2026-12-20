"""
Retention analytics: matrix assembly, KPI aggregation and channel churn.

Everything here is pure computation over rows already fetched for the signed-in
analyst, so it is trivially testable without a database.
"""
module Metrics

using ..Models

export percent, retention_matrix, retention_curve, channel_churn, dashboard_kpis,
       MatrixCell, MatrixRow, ChannelRow, Kpis, format_pct, format_int

"Retention percentage, clamped to 0..100. A zero-size cohort yields `nothing`."
function percent(retained::Integer, size::Integer)
    size <= 0 && return nothing
    value = 100.0 * Float64(retained) / Float64(size)
    clamp(value, 0.0, 100.0)
end

format_pct(value::Nothing) = "—"
format_pct(value::Real) = string(round(Float64(value), digits = 1), "%")

function format_int(value::Real)
    number = round(Int, value)
    digits = string(abs(number))
    (negative, digits) = startswith(digits, "-") ? (true, digits[2:end]) : (false, digits)
    grouped = String[]
    while length(digits) > 3
        pushfirst!(grouped, digits[end-2:end])
        digits = digits[1:end-3]
    end
    pushfirst!(grouped, digits)
    (negative ? "-" : "") * join(grouped, ",")
end

struct MatrixCell
    week::Int
    retained::Int
    pct::Union{Nothing,Float64}
end

struct MatrixRow
    cohort::Cohort
    cells::Vector{MatrixCell}
    size::Int
    week1_pct::Union{Nothing,Float64}
    week4_pct::Union{Nothing,Float64}
    final_week::Union{Nothing,Int}
    final_pct::Union{Nothing,Float64}
end

struct ChannelRow
    channel::String
    cohorts::Int
    size::Int
    retained_week1::Int
    retention_pct::Float64
    churn_pct::Float64
end

struct Kpis
    cohorts::Int
    total_signups::Int
    avg_week1::Union{Nothing,Float64}
    avg_week4::Union{Nothing,Float64}
    week1_churn::Union{Nothing,Float64}
    channels::Int
    best_channel::Union{Nothing,String}
    horizon::Int
end

"""
    retention_matrix(cohorts, retention)

Build the cross-cohort matrix. `retention` is `Dict{cohort_id => Dict{week => retained}}`.
Returns `(rows, max_week)` where `max_week` is at least 0.
"""
function retention_matrix(cohorts::Vector{Cohort}, retention::Dict{Int,Dict{Int,Int}})
    max_week = 0
    for cohort in cohorts
        weeks = get(retention, cohort.id, Dict{Int,Int}())
        for week in keys(weeks)
            max_week = max(max_week, Int(week))
        end
    end

    built = MatrixRow[]
    for cohort in cohorts
        weeks = get(retention, cohort.id, Dict{Int,Int}())
        cells = MatrixCell[]
        for week in 0:max_week
            if haskey(weeks, week)
                retained = weeks[week]
                push!(cells, MatrixCell(week, retained, percent(retained, cohort.size)))
            else
                push!(cells, MatrixCell(week, 0, nothing))
            end
        end
        pct_at(week) = haskey(weeks, week) ? percent(weeks[week], cohort.size) : nothing
        final_week = isempty(weeks) ? nothing : maximum(keys(weeks))
        push!(built, MatrixRow(cohort, cells, cohort.size, pct_at(1), pct_at(4),
                               final_week, final_week === nothing ? nothing : pct_at(final_week)))
    end
    (built, max_week)
end

"""
    retention_curve(weeks)

Ordered `(week, retained, pct)` points for a single cohort, skipping weeks the
analyst has not recorded yet.
"""
function retention_curve(cohort::Cohort, weeks::Dict{Int,Int})
    points = Tuple{Int,Int,Float64}[]
    for week in sort(collect(keys(weeks)))
        value = percent(weeks[week], cohort.size)
        value === nothing && continue
        push!(points, (Int(week), Int(weeks[week]), value))
    end
    points
end

"""
    channel_churn(cohorts, retention)

Weighted churn by acquisition channel: pool the week-1 retained users against the
pooled cohort size so small cohorts cannot distort the ranking.
"""
function channel_churn(cohorts::Vector{Cohort}, retention::Dict{Int,Dict{Int,Int}})
    buckets = Dict{String,Vector{Cohort}}()
    for cohort in cohorts
        push!(get!(buckets, cohort.channel, Cohort[]), cohort)
    end

    built = ChannelRow[]
    for (channel, members) in buckets
        size = sum(cohort.size for cohort in members)
        retained = 0
        for cohort in members
            weeks = get(retention, cohort.id, Dict{Int,Int}())
            retained += get(weeks, 1, 0)
        end
        retention_value = size == 0 ? 0.0 : 100.0 * retained / size
        push!(built, ChannelRow(channel, length(members), size, retained,
                                retention_value, 100.0 - retention_value))
    end
    sort!(built, by = row -> (-row.churn_pct, row.channel))
    built
end

"""
    dashboard_kpis(cohorts, retention)

Headline numbers for the dashboard strip. Returns zeroes — never `NaN` — for an
empty workspace.
"""
function dashboard_kpis(cohorts::Vector{Cohort}, retention::Dict{Int,Dict{Int,Int}})
    isempty(cohorts) && return Kpis(0, 0, nothing, nothing, nothing, 0, nothing, 0)

    size_total = sum(cohort.size for cohort in cohorts)
    week1 = 0
    week1_size = 0
    week4 = 0
    week4_size = 0
    horizon = 0

    for cohort in cohorts
        weeks = get(retention, cohort.id, Dict{Int,Int}())
        if isempty(weeks)
            continue
        end
        horizon = max(horizon, maximum(keys(weeks)))
        if haskey(weeks, 1)
            week1 += weeks[1]
            week1_size += cohort.size
        end
        if haskey(weeks, 4)
            week4 += weeks[4]
            week4_size += cohort.size
        end
    end

    channels = channel_churn(cohorts, retention)
    best = isempty(channels) ? nothing : channels[end].channel # lowest churn (sorted desc)
    avg_week1 = week1_size == 0 ? nothing : percent(week1, week1_size)
    avg_week4 = week4_size == 0 ? nothing : percent(week4, week4_size)

    Kpis(length(cohorts), size_total, avg_week1, avg_week4,
         avg_week1 === nothing ? nothing : 100.0 - avg_week1,
         length(channels), best, horizon)
end

end
