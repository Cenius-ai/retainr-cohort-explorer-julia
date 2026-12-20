"""
Idempotent demo seed.

Creates the standard demo account (`cenius@cenius.ai` / `cenius`) plus a second
analyst so workspace isolation is demonstrable, and fills both with realistic
weekly cohorts across several acquisition channels.

The seed never binds an HTTP port — it runs, writes, and exits.
"""
module Seed


using ..AppConfig
using ..DB
using ..Models
using ..Security

export seed!, SEED_COHORTS

# (name, channel, signup week, size, weeks recorded)
# Retention is generated deterministically from the channel curve below so the
# data is varied and realistic but identical on every run.
const SEED_COHORTS = [
    ("September 2024 · Organic", "Organic Search", "2024-09-02", 1240, 9),
    ("September 2024 · Paid", "Paid Search", "2024-09-02", 860, 9),
    ("September 2024 · Content", "Content", "2024-09-02", 1510, 9),
    ("October 2024 · Organic", "Organic Search", "2024-10-07", 1320, 8),
    ("October 2024 · Referral", "Referral", "2024-10-07", 480, 8),
    ("October 2024 · Social", "Social", "2024-10-07", 960, 8),
    ("November 2024 · Content", "Content", "2024-11-04", 1680, 7),
    ("November 2024 · Paid", "Paid Search", "2024-11-04", 1120, 7),
    ("December 2024 · Referral", "Referral", "2024-12-02", 640, 6),
    ("January 2025 · Organic", "Organic Search", "2025-01-06", 1520, 5),
    ("February 2025 · Social", "Social", "2025-02-03", 880, 4),
    ("March 2025 · Partner", "Partner", "2025-03-03", 420, 3),
]

# Week-1 retention baseline per channel, then a per-week decay factor.
const CHANNEL_BASELINE = Dict(
    "Organic Search" => 0.52,
    "Paid Search" => 0.38,
    "Content" => 0.57,
    "Social" => 0.31,
    "Referral" => 0.63,
    "Product Hunt" => 0.44,
    "Partner" => 0.49,
)

const SECOND_ANALYST = (
    email = "growth@retainr.app",
    username = "growth",
    password = "growth-demo-2024",
    cohorts = [
        ("Q1 2025 · Partner push", "Partner", "2025-01-06", 320, 6),
        ("Q1 2025 · Product Hunt", "Product Hunt", "2025-02-03", 540, 5),
        ("Q1 2025 · Referral", "Referral", "2025-03-03", 210, 3),
    ],
)

"""
    retention_series(size, weeks, channel, seed_index)

Deterministic decay curve: week 1 uses the channel baseline, later weeks decay
with a channel-specific rate plus a small stable jitter per cohort.
"""
function retention_series(size::Int, weeks::Int, channel::AbstractString, seed_index::Int)
    baseline = get(CHANNEL_BASELINE, channel, 0.45)
    decay = 0.82 + 0.03 * (seed_index % 3)  # 0.82 / 0.85 / 0.88
    values = Dict{Int,Int}()
    values[0] = size
    for week in 1:(weeks - 1)
        factor = baseline * decay^(week - 1)
        jitter = 1.0 + 0.02 * ((seed_index + week) % 5 - 2) / 2
        retained = round(Int, size * factor * jitter)
        values[week] = clamp(retained, 0, size)
    end
    values
end

"""
    seed_cohorts_for(user_id, definitions)

Insert the given `(name, channel, week, size, weeks)` tuples for `user_id`,
skipping the whole set when the analyst already has cohorts.
"""
function seed_cohorts_for(user_id::Int, definitions; label::AbstractString = "workspace")
    existing = Models.cohort_count(user_id)
    if existing > 0
        println("[seed] $(label) already has $(existing) cohorts — skipping")
        return 0
    end

    created = 0
    transaction() do _
        for (index, (name, channel, signup_week, size, weeks)) in enumerate(definitions)
            cohort_id = Models.create_cohort(user_id; name = name, channel = channel,
                                             signup_week = signup_week, size = size)
            for (week, retained) in retention_series(size, weeks, channel, index)
                Models.upsert_retention_week(cohort_id, week, retained)
            end
            created += 1
        end
    end
    println("[seed] inserted $(created) cohorts for $(label)")
    created
end

"""
    seed!(; quiet = false)

Create the schema if needed, then ensure both demo accounts and their cohorts
exist. Safe to run repeatedly.
"""
function seed!(; quiet::Bool = false)
    DB.handle()
    DB.ensure_schema()

    demo = Models.build_demo_user(AppConfig.Demo.EMAIL, AppConfig.Demo.USERNAME,
                                  AppConfig.Demo.PASSWORD)
    seeded = seed_cohorts_for(demo.id, SEED_COHORTS; label = AppConfig.Demo.EMAIL)

    analyst = Models.build_demo_user(SECOND_ANALYST.email, SECOND_ANALYST.username,
                                     SECOND_ANALYST.password)
    seeded += seed_cohorts_for(analyst.id, SECOND_ANALYST.cohorts;
                               label = SECOND_ANALYST.email)

    quiet || println("[seed] demo workspace ready — sign in as $(AppConfig.Demo.EMAIL) / $(AppConfig.Demo.PASSWORD)")
    seeded
end

end
