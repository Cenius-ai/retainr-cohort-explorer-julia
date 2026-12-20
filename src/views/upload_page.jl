"""
CSV import screen: file picker, validation summary and the confirm-import preview.
"""
module UploadPage

using ..CSVImport
using ..Common

export upload_page, template_download_page

function preview_table(cohorts::Vector{ParsedCohort})
    isempty(cohorts) && return ""
    rows = String[]
    for parsed in cohorts
        weeks = sort(collect(keys(parsed.weeks)))
        first_week = isempty(weeks) ? nothing : parsed.weeks[1]
        week_html = join(["""
          <li>W$(week) <strong>$(fmt_int(parsed.weeks[week]))</strong></li>
          """ for week in weeks[1:min(end, 8)]], "")
        push!(rows, """
        <tr>
          <th scope="row" class="row-head">$(esc_html(parsed.name))<span class="row-sub">line $(parsed.line)</span></th>
          <td><span class="pill">$(esc_html(parsed.channel))</span></td>
          <td class="nowrap">$(esc_html(human_date(parsed.signup_week)))</td>
          <td class="num">$(fmt_int(parsed.size))</td>
          <td class="num">$(first_week === nothing ? "—" : fmt_int(first_week))</td>
          <td class="cell-inline-list">$(isempty(week_html) ? "<span class=\"muted\">no weeks</span>" : "<ul class=\"week-chips\">$(week_html)</ul>")</td>
        </tr>
        """)
    end
    """
    <div class="table-scroll">
      <table class="data-table">
        <caption class="sr-only">Preview of the cohorts that will be imported.</caption>
        <thead>
          <tr>
            <th scope="col" class="row-head">Cohort</th>
            <th scope="col">Channel</th>
            <th scope="col">Signup week</th>
            <th scope="col" class="num">Size</th>
            <th scope="col" class="num">W1 retained</th>
            <th scope="col">Weeks detected</th>
          </tr>
        </thead>
        <tbody>
          $(join(rows, "\n"))
        </tbody>
      </table>
    </div>
    """
end

function error_summary(errors::Vector{RowError})
    isempty(errors) && return ""
    items = join(["<li><span class=\"error-line\">Line $(error.line)</span> $(esc_html(error.message))</li>"
                  for error in errors[1:min(end, 20)]], "\n")
    more = length(errors) > 20 ? "<li class=\"muted\">…and $(length(errors) - 20) more.</li>" : ""
    """
    <div class="banner banner--error" role="alert">
      <span class="banner-icon" aria-hidden="true">!</span>
      <div>
        <p><strong>$(length(errors)) row $(length(errors) == 1 ? "problem" : "problems") found — nothing was imported.</strong></p>
        <ul class="error-list">$(items)$(more)</ul>
      </div>
    </div>
    """
end

function warning_summary(warnings::Vector{String})
    isempty(warnings) && return ""
    items = join(["<li>$(esc_html(warning))</li>" for warning in warnings[1:min(end, 10)]], "\n")
    """
    <div class="banner banner--notice" role="status">
      <span class="banner-icon" aria-hidden="true"></span>
      <div>
        <p><strong>Heads up</strong></p>
        <ul class="error-list">$(items)</ul>
      </div>
    </div>
    """
end

"""
    upload_page(ctx; stage, errors, warnings, banner)

`stage` is the parsed-but-unconfirmed import: a named tuple with `token` and
`cohorts`. When it is `nothing` the page shows the file picker.
"""
function upload_page(ctx::PageContext, stage; errors::Vector{RowError} = RowError[],
                     warnings::Vector{String} = String[], banner = nothing)
    banner_html = banner === nothing ? "" : """
    <div class="banner banner--error" role="alert">
      <span class="banner-icon" aria-hidden="true">!</span>
      <p>$(esc_html(banner))</p>
    </div>
    """

    upload_form = """
    <form method="post" action="/upload" enctype="multipart/form-data" class="form upload-form">
      <input type="hidden" name="_csrf" value="$(esc_html(ctx.csrf))">
      <input type="hidden" name="action" value="preview">
      <div class="field">
        <label for="csv">Cohort CSV file</label>
        <input type="file" id="csv" name="csv" accept=".csv,text/csv" required>
        <p class="field-hint">UTF-8 CSV up to 2 MB and 500 rows. Nothing is written until you confirm.</p>
      </div>
      <div class="form-actions">
        <button type="submit" class="btn btn--primary" data-busy-label="Validating…">Preview rows</button>
        <a class="btn btn--ghost" href="/upload/template.csv">Download template</a>
      </div>
    </form>
    """

    preview_section = stage === nothing ? "" : """
    <section class="card">
      $(Common.card_header("Preview", "$(length(stage.cohorts)) cohorts ready to import"))
      $(preview_table(stage.cohorts))
      <form method="post" action="/upload" class="form">
        <input type="hidden" name="_csrf" value="$(esc_html(ctx.csrf))">
        <input type="hidden" name="action" value="import">
        <input type="hidden" name="token" value="$(esc_html(stage.token))">
        <div class="form-actions">
          <button type="submit" class="btn btn--primary" data-busy-label="Importing…">Import $(length(stage.cohorts)) cohorts</button>
          <a class="btn btn--ghost" href="/upload">Discard and choose another file</a>
        </div>
      </form>
    </section>
    """

    body = """
    <div class="page-head">
      <div>
        <h1>Import cohorts from CSV</h1>
        <p class="page-sub">Bulk-load signup weeks and weekly retained users. Imports are all-or-nothing.</p>
      </div>
      <div class="page-actions">
        <a class="btn btn--ghost" href="/cohorts">Back to cohorts</a>
      </div>
    </div>

    $(banner_html)
    $(error_summary(errors))
    $(warning_summary(warnings))

    <div class="form-grid">
      <section class="card">
        $(Common.card_header("Choose a file"))
        $(upload_form)
      </section>

      <section class="card card--aside">
        $(Common.card_header("Required columns"))
        <ul class="spec-list">
          <li><code>name</code> — cohort label, 80 characters or fewer</li>
          <li><code>channel</code> — acquisition channel, free text</li>
          <li><code>signup_week</code> — a date such as <code>2024-09-02</code></li>
          <li><code>size</code> — signups in that week (positive whole number)</li>
          <li><code>week_1</code> … <code>week_8</code> — retained users (next field total), up to <code>week_52</code></li>
        </ul>
        <p class="aside-note">Column order does not matter and a UTF-8 BOM is tolerated. Rows with a retained count larger than the cohort size are rejected.</p>
      </section>
    </div>

    $(preview_section)
    """

    Common.layout(title = "Import CSV", ctx = ctx, body = body,
                  description = "Upload a cohort CSV, preview the parsed rows, then import them transactionally.")
end

end
