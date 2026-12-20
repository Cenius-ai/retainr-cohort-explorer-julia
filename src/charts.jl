"""
Inline SVG chart rendering.

All charts are generated server-side from stored aggregates — no chart library,
no CDN, no canvas. Series colours are plain hex because SVG `stroke`/`fill`
values must be concrete colours (the CSS layer maps classes to tokens).
"""
module Charts

using ..Metrics

export retention_curve_svg, churn_bars_svg, sparkline_svg

const VIEW_W = 660
const VIEW_H = 300
const PAD_LEFT = 52
const PAD_RIGHT = 18
const PAD_TOP = 20
const PAD_BOTTOM = 38

round_tick(value::Float64) = string(round(value, digits = 1), "%")

"Human week label: `W0`, `W1`, …"
week_label(week::Integer) = "W$(week)"

"Minimal attribute escaping for values interpolated into generated markup."
function attr(value)
    text = value isa AbstractString ? String(value) : string(value)
    text = replace(text, '&' => "&amp;")
    text = replace(text, '<' => "&lt;")
    text = replace(text, '>' => "&gt;")
    text = replace(text, '"' => "&quot;")
    replace(text, '\'' => "&#39;")
end

"""
    retention_curve_svg(points; title)

Line chart of one cohort's retention percentage by week.
`points` is a vector of `(week, retained_users, percentage)`.
"""
function retention_curve_svg(points::Vector{Tuple{Int,Int,Float64}}; title::AbstractString = "")
    isempty(points) && return ""

    plot_w = VIEW_W - PAD_LEFT - PAD_RIGHT
    plot_h = VIEW_H - PAD_TOP - PAD_BOTTOM
    max_week = max(1, maximum(first.(points)))

    x_for(week) = PAD_LEFT + plot_w * (week / max_week)
    y_for(pct) = PAD_TOP + plot_h * (1 - clamp(pct, 0.0, 100.0) / 100.0)

    parts = String[]
    push!(parts, """<svg class="chart" viewBox="0 0 $VIEW_W $VIEW_H" role="img" aria-label="$(attr(title))" preserveAspectRatio="xMidYMid meet">""")

    for tick in 0:25:100
        y = y_for(Float64(tick))
        push!(parts, """<line class="chart-grid" x1="$PAD_LEFT" y1="$(round(y, digits = 1))" x2="$(VIEW_W - PAD_RIGHT)" y2="$(round(y, digits = 1))" />""")
        push!(parts, """<text class="chart-axis-label" x="$(PAD_LEFT - 10)" y="$(round(y + 4, digits = 1))" text-anchor="end">$(round_tick(Float64(tick)))</text>""")
    end

    for (week, _, _) in points
        x = x_for(week)
        push!(parts, """<line class="chart-grid" x1="$(round(x, digits = 1))" y1="$PAD_TOP" x2="$(round(x, digits = 1))" y2="$(PAD_TOP + plot_h)" />""")
        push!(parts, """<text class="chart-axis-label" x="$(round(x, digits = 1))" y="$(VIEW_H - PAD_BOTTOM + 20)" text-anchor="middle">$(week_label(week))</text>""")
    end

    push!(parts, """<text class="chart-axis-title" x="$PAD_LEFT" y="12" text-anchor="start">RETENTION %</text>""")
    push!(parts, """<text class="chart-axis-title" x="$(VIEW_W - PAD_RIGHT)" y="$(VIEW_H - PAD_BOTTOM + 34)" text-anchor="end">WEEKS SINCE SIGNUP</text>""")

    coords = [(round(x_for(week), digits = 1), round(y_for(pct), digits = 1)) for (week, _, pct) in points]
    polyline = join(["$(x),$(y)" for (x, y) in coords], " ")
    baseline = PAD_TOP + plot_h
    area = "M $(coords[1][1]) $baseline " * join(["L $(x) $(y)" for (x, y) in coords], " ") * " L $(coords[end][1]) $baseline Z"
    push!(parts, """<path class="chart-area" d="$area" />""")
    push!(parts, """<polyline class="chart-series" points="$polyline" />""")

    for (index, (week, retained, pct)) in enumerate(points)
        (x, y) = coords[index]
        push!(parts, """<circle class="chart-point" cx="$x" cy="$y" r="4"><title>$(week_label(week)): $(round(pct, digits = 1))% ($(retained) users)</title></circle>""")
        if index == 1 || index == length(points)
            anchor = index == 1 ? "start" : "end"
            dx = index == 1 ? 9 : -9
            push!(parts, """<text class="chart-value" x="$(x + dx)" y="$(y - 10)" text-anchor="$anchor">$(round(pct, digits = 1))%</text>""")
        end
    end

    push!(parts, "</svg>")
    join(parts, "\n")
end

"""
    churn_bars_svg(rows)

Horizontal bars: one per acquisition channel, worst churn first.
"""
function churn_bars_svg(rows::Vector{ChannelRow})
    isempty(rows) && return ""
    row_h = 40
    height = row_h * length(rows) + 18
    width = 640
    label_w = 150
    bar_w = width - label_w - 90

    parts = String[]
    push!(parts, """<svg class="chart" viewBox="0 0 $width $height" role="img" aria-label="Week-1 churn rate by acquisition channel" preserveAspectRatio="xMidYMid meet">""")
    for (index, row) in enumerate(rows)
        y = 9 + (index - 1) * row_h
        filled = max(1.5, bar_w * clamp(row.churn_pct, 0.0, 100.0) / 100.0)
        push!(parts, """<text class="chart-axis-label" x="0" y="$(y + 21)">$(attr(row.channel))</text>""")
        push!(parts, """<rect class="chart-bar-track" x="$label_w" y="$(y + 8)" width="$bar_w" height="18" rx="4" />""")
        push!(parts, """<rect class="chart-bar" x="$label_w" y="$(y + 8)" width="$(round(filled, digits = 1))" height="18" rx="4"><title>$(attr(row.channel)): $(round(row.churn_pct, digits = 1))% churn across $(row.cohorts) cohort(s)</title></rect>""")
        push!(parts, """<text class="chart-value" x="$(label_w + bar_w + 10)" y="$(y + 21)">$(round(row.churn_pct, digits = 1))%</text>""")
    end
    push!(parts, "</svg>")
    join(parts, "\n")
end

"""
    sparkline_svg(values)

Tiny trend line for the bento anchor cell. Returns `""` for fewer than two points.
"""
function sparkline_svg(values::Vector{Float64}; width::Int = 260, height::Int = 64)
    length(values) < 2 && return ""
    lo = minimum(values)
    hi = maximum(values)
    span = hi - lo
    span = span <= 0 ? 1.0 : span
    step = width / (length(values) - 1)
    points = [((index - 1) * step, height - 6 - (value - lo) / span * (height - 14))
              for (index, value) in enumerate(values)]
    rounded = [(round(x, digits = 1), round(y, digits = 1)) for (x, y) in points]
    polyline = join(["$(x),$(y)" for (x, y) in rounded], " ")
    last_x, last_y = rounded[end]
    """
    <svg class="sparkline" viewBox="0 0 $width $height" role="img" aria-label="Average retention trend across cohorts" preserveAspectRatio="none">
      <polyline class="sparkline-series" points="$polyline" />
      <circle class="chart-point" cx="$last_x" cy="$last_y" r="3.5" />
    </svg>
    """
end

end
