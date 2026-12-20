"""
Sign-in and sign-up screens.
"""
module AuthPages

using ..AppConfig
using ..Common

export login_page, signup_page

"Field-level error message, or an empty string."
field_error(errors, field::Symbol) =
    (errors !== nothing && haskey(errors, field)) ? """
    <p class="field-error" id="$(String(field))-error">$(esc_html(errors[field]))</p>
    """ : ""

function form_banner(message)
    message === nothing && return ""
    """
    <div class="banner banner--error" role="alert">
      <span class="banner-icon" aria-hidden="true">!</span>
      <p>$(esc_html(message))</p>
    </div>
    """
end

"""
    login_page(; identifier, banner, errors)

The sign-in card. Always shows the demo credential hint so a reviewer can get in.
"""
function login_page(; identifier::AbstractString = "", banner = nothing, errors = nothing)
    body = """
    <div class="auth-card">
      <div class="auth-brand">
        <span class="brand-mark brand-mark--lg" aria-hidden="true">
          <svg viewBox="0 0 24 24" width="26" height="26" aria-hidden="true"><rect x="1" y="13" width="5" height="10" rx="1.4"></rect><rect x="9" y="8" width="5" height="15" rx="1.4" opacity="0.72"></rect><rect x="17" y="3" width="5" height="20" rx="1.4" opacity="0.44"></rect></svg>
        </span>
        <div>
          <p class="auth-product">$(esc_html(AppConfig.APP_NAME))</p>
          <p class="auth-tagline">$(esc_html(AppConfig.APP_TAGLINE))</p>
        </div>
      </div>

      <h1 class="auth-title">Sign in</h1>
      <p class="auth-sub">Weekly cohorts, retention curves and channel churn in one place.</p>

      $(form_banner(banner))

      <form method="post" action="/login" class="form" novalidate>
        <div class="field">
          <label for="email">Email or username</label>
          <input type="text" id="email" name="email" value="$(esc_html(identifier))"
                 autocomplete="username" autocapitalize="none" spellcheck="false"
                 inputmode="email" required aria-describedby="email-error">
          $(field_error(errors, :email))
        </div>
        <div class="field">
          <label for="password">Password</label>
          <input type="password" id="password" name="password" autocomplete="current-password"
                 required aria-describedby="password-error">
          $(field_error(errors, :password))
        </div>
        <button type="submit" class="btn btn--primary btn--block" data-busy-label="Signing in…">Sign in</button>
      </form>

      <p class="demo-hint" role="note">
        <span class="demo-hint-label">Demo account</span>
        <code>cenius@cenius.ai</code> / <code>cenius</code>
      </p>

      <p class="auth-alt">New here? <a href="/signup">Create an account</a></p>
    </div>
    """
    Common.auth_layout(title = "Sign in", body = body)
end

"""
    signup_page(; email, banner, errors)

Account creation card with inline validation messages.
"""
function signup_page(; email::AbstractString = "", banner = nothing, errors = nothing)
    body = """
    <div class="auth-card">
      <div class="auth-brand">
        <span class="brand-mark brand-mark--lg" aria-hidden="true">
          <svg viewBox="0 0 24 24" width="26" height="26" aria-hidden="true"><rect x="1" y="13" width="5" height="10" rx="1.4"></rect><rect x="9" y="8" width="5" height="15" rx="1.4" opacity="0.72"></rect><rect x="17" y="3" width="5" height="20" rx="1.4" opacity="0.44"></rect></svg>
        </span>
        <div>
          <p class="auth-product">$(esc_html(AppConfig.APP_NAME))</p>
          <p class="auth-tagline">$(esc_html(AppConfig.APP_TAGLINE))</p>
        </div>
      </div>

      <h1 class="auth-title">Create your workspace</h1>
      <p class="auth-sub">Your cohorts live in this deployment's SQLite file — nothing leaves the host.</p>

      $(form_banner(banner))

      <form method="post" action="/signup" class="form" novalidate>
        <div class="field">
          <label for="email">Work email</label>
          <input type="email" id="email" name="email" value="$(esc_html(email))"
                 autocomplete="email" autocapitalize="none" spellcheck="false"
                 required aria-describedby="email-error">
          $(field_error(errors, :email))
        </div>
        <div class="field">
          <label for="password">Password</label>
          <input type="password" id="password" name="password" autocomplete="new-password"
                 required aria-describedby="password-error">
          <p class="field-hint">At least 8 characters.</p>
          $(field_error(errors, :password))
        </div>
        <button type="submit" class="btn btn--primary btn--block" data-busy-label="Creating…">Create account</button>
      </form>

      <p class="auth-alt">Already have an account? <a href="/login">Sign in</a></p>
    </div>
    """
    Common.auth_layout(title = "Create account", body = body)
end

end
