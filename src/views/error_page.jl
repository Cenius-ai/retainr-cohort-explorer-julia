"""
Friendly error screens — never leak exception text or internal identifiers.
"""
module ErrorPage

using ..Common

export not_found_page, internal_error_page

"""
    not_found_page(ctx, message)

404 screen for a missing or not-owned resource. `message` is a safe, generic
sentence chosen by the caller.
"""
function not_found_page(ctx::PageContext, message::AbstractString = "That page does not exist.")
    body = """
    <div class="page-head">
      <div>
        <h1>Not found</h1>
        <p class="page-sub">$(esc_html(message))</p>
      </div>
      <div class="page-actions">
        <a class="btn btn--primary" href="/">Back to dashboard</a>
      </div>
    </div>
    <section class="card">
      $(Common.empty_state("Nothing to show here",
          "The cohort may have been deleted, or it belongs to a different workspace.",
          "<div class=\"empty-actions\"><a class=\"btn btn--ghost\" href=\"/cohorts\">Browse your cohorts</a></div>"))
    </section>
    """
    Common.layout(title = "Not found", ctx = ctx, body = body)
end

"""
    internal_error_page(ctx)

500 screen. The detail lives in the server log, never in the response body.
"""
function internal_error_page(ctx::PageContext)
    body = """
    <div class="page-head">
      <div>
        <h1>Something went wrong</h1>
        <p class="page-sub">The action could not be completed. Nothing was changed.</p>
      </div>
      <div class="page-actions">
        <a class="btn btn--primary" href="/">Back to dashboard</a>
      </div>
    </div>
    <section class="card">
      $(Common.empty_state("The request failed",
          "Try again — if it keeps failing, the server log has the full details.",
          "<div class=\"empty-actions\"><button type=\"button\" class=\"btn btn--ghost\" data-history-back=\"true\">Go back</button></div>"))
    </section>
    """
    Common.layout(title = "Something went wrong", ctx = ctx, body = body)
end

end
