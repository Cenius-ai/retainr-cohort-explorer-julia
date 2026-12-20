"""
Retainr Cohort Explorer — weekly cohort retention analysis built on Julia +
Genie.jl with embedded SQLite persistence.

Module layout:

- `AppConfig`   runtime configuration (all values have working defaults)
- `Security`    PBKDF2 password hashing, secrets, HTML escaping
- `DB`          SQLite connection, schema bootstrap, query helpers
- `Models`      user / session / cohort / retention data access
- `Metrics`     retention matrix, KPIs and weighted channel churn
- `Charts`      server-rendered inline SVG
- `Common`      page shell, navigation and formatting helpers
- `Validation`  form input validation
- `CSVImport`   cohort CSV parsing, validation and transactional import
- `Web`         cookies, sessions, CSRF, security headers, responses
- view modules  `AuthPages`, `DashboardPage`, `CohortPages`, `UploadPage`,
                `ErrorPage`
- `Routes`      handlers and route registration
- `Seed`        idempotent demo data
- `Server`      boot sequence
"""
module Retainr

include("config.jl")
include("security.jl")
include("db.jl")
include("models.jl")
include("metrics.jl")
include("charts.jl")

include("views/common.jl")

include("validation.jl")
include("csvimport.jl")
include("web.jl")

include("views/auth_pages.jl")
include("views/dashboard_page.jl")
include("views/cohort_pages.jl")
include("views/upload_page.jl")
include("views/error_page.jl")

include("routes.jl")
include("seed.jl")
include("server.jl")

export AppConfig, Security, DB, Models, Metrics, Charts, Common, Validation,
       CSVImport, Web, Routes, Seed, Server

end
