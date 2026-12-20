# Retainr Cohort Explorer — production-ready Julia monitoring dashboard starter

Need a self-hosted monitoring dashboard? **Retainr Cohort Explorer** is the open-source answer: a Julia project you can clone, run, and own. Retainr Cohort Explorer is a clean, minimal, open-source full-stack web app built on Julia + Genie.jl that lets analysts sign up, sign in, create weekly signup cohorts, view a retention matrix and per-cohort retention…. Every Retainr Cohort Explorer line of code is here — no stripped demo, no paywalled features. Apache-2.0-licensed; [remix Retainr Cohort Explorer on cenius.ai](https://cenius.ai/marketplace/p/retainr-cohort-explorer?ref=gh&utm_campaign=retainr-cohort-explorer-julia) for a bespoke custom version.


[![License: Apache 2.0](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](LICENSE) ![Stack](https://img.shields.io/badge/Stack-Julia-3b82f6) [![Built with cenius.ai](https://img.shields.io/badge/Built%20with-cenius.ai-8b5cf6)](https://cenius.ai)

[![Open in cenius.ai](https://img.shields.io/badge/▶%20Open%20%26%20edit%20in-cenius.ai-8b5cf6?style=for-the-badge)](https://cenius.ai/marketplace/p/retainr-cohort-explorer?ref=gh&utm_campaign=retainr-cohort-explorer-julia)

> **▶ [Open & edit in cenius.ai](https://cenius.ai/marketplace/p/retainr-cohort-explorer?ref=gh&utm_campaign=retainr-cohort-explorer-julia)** — one click to an editable workspace: describe changes in plain English, get an instant preview, one-click deploy and host. Modifications made on the platform come with full rebrand & relicense rights.

_Local clone? See [Quick start](#quick-start) below. cenius.ai is the zero-setup path._

## Demo

![Retainr Cohort Explorer — monitoring dashboard](.github/media/poster.png)

![Retainr Cohort Explorer demo — monitoring dashboard built with Julia](.github/media/hero_flagship.gif)

▶ **[Video walkthrough](https://cenius.ai/marketplace/p/retainr-cohort-explorer?ref=gh&utm_campaign=retainr-cohort-explorer-julia)** — see the app in action on the cenius.ai project page · [MP4 file](.github/media/demo.mp4)

## Screenshots

<img src=".github/media/shot-1.png" width="32%" alt="Retainr Cohort Explorer monitoring dashboard screenshot 1"/> <img src=".github/media/shot-2.png" width="32%" alt="Retainr Cohort Explorer monitoring dashboard screenshot 2"/> <img src=".github/media/shot-3.png" width="32%" alt="Retainr Cohort Explorer monitoring dashboard screenshot 3"/>

## Quick start

```bash
./install.sh   # installs dependencies + seeds demo data
```

See [`INSTALL.md`](INSTALL.md) for full setup and usage instructions.

## Usage guide

A walkthrough of every screen, in the order a new analyst would meet them.

### 1. Sign in

Open <http://localhost:8000>. You land on the sign-in card.

- Sign in with the demo analyst: **`cenius@cenius.ai` / `cenius`** (the credential is
  printed on the card — there is no reason to guess).
- Or create your own workspace at `/signup`. Emails are validated, passwords must be
  at least 8 characters, and both messages appear inline under the field that failed.

The session is a server-side row referenced by an `HttpOnly`, `SameSite=Lax` cookie.
"Sign out" in the top-right deletes the row and clears the cookie, so the back button
cannot resurrect the session.

### 2. Dashboard (`/`)

The dashboard answers "how are we retaining?" in four blocks, top to bottom.

**KPI bento.** One 2×2 anchor cell (average week-1 retention, with a sparkline of
the average retention curve) and four 1×1 cells: cohorts tracked, total signups,
week-1 churn (with its drift to week 4), and the healthiest channel. The small
uppercase chips (`WEEK 1`, `HORIZON`, `BEST`) are leader-line callouts on the
metrics that carry the headline.

**Retention matrix.** One row per cohort, one column per week since signup.
Every cell is a percentage of that cohort's original size — week 0 is always 100%
of the cohort. Cells are heat-tinted, so a decaying triangle is visible at a
glance; `—` marks a week the analyst has not recorded yet. The cohort column is
sticky and the table scrolls horizontally rather than squashing on narrow screens.

_Full guide: [`USAGE.md`](USAGE.md)_

## Features

- Email/password authentication
- Cohort CRUD with weekly signup data
- Cross-cohort retention matrix
- Per-cohort retention curve
- Churn rate by acquisition channel
- Cohort CSV upload
- Dashboard overview

## Architecture

Folder layout: `bin/`, `data/`, `db/`, `public/`, `src/`, `test/`. One command (`./install.sh`) covers dependency setup and demo-data seeding. Built in Julia (59 files). For environment-specific setup, see [`INSTALL.md`](INSTALL.md).

## FAQ

### How do I run Retainr Cohort Explorer on my own server?

Pull the repo, run `./install.sh`, and you are up — the script installs packages and pre-seeds the database. [`INSTALL.md`](INSTALL.md) covers any platform-specific tweaks.

### Can I remove the Retainr Cohort Explorer name and use my own?

White-labeling is supported: fork the MIT-licensed source and rebrand it yourself, or use [cenius.ai](https://cenius.ai/marketplace/p/retainr-cohort-explorer?ref=gh&utm_campaign=retainr-cohort-explorer-julia) to make changes in a guided workspace — platform modifications come with full rebrand rights.

### Is it OK to ship Retainr Cohort Explorer as part of a product?

Yes — it ships under the Apache-2.0 license, which permits commercial use, modification and redistribution. The full text is in [LICENSE](LICENSE).

### How is Retainr Cohort Explorer built technically?

Powered by Julia. This repo is the real thing — full source, seed data, and all — ready to clone and start up. Highlights include cohort CSV upload.

### Is there a no-code way to modify Retainr Cohort Explorer?

[cenius.ai](https://cenius.ai/marketplace/p/retainr-cohort-explorer?ref=gh&utm_campaign=retainr-cohort-explorer-julia) handles the implementation. Tell it what you want in everyday words, pick up the updated build. No coding needed.

## License & rebranding

Released under the [Apache License 2.0](LICENSE) (© 2026 Cenius AI) — free for personal and commercial use. The Cenius name/logo are trademarks (see NOTICE).

**Need a customized version?** [Remix this app on cenius.ai](https://cenius.ai/marketplace/p/retainr-cohort-explorer?ref=gh&utm_campaign=retainr-cohort-explorer-julia) — modifications made on the platform come with **full rebrand & relicense rights** over your derivative.

## Built with cenius.ai

This entire application — code, design, seeded demo data — was generated on **[cenius.ai](https://cenius.ai)** from a plain-English description.

- 🚀 [Build your own app on cenius.ai](https://cenius.ai)
- 🎛️ [Remix Retainr Cohort Explorer on the marketplace](https://cenius.ai/marketplace/p/retainr-cohort-explorer?ref=gh&utm_campaign=retainr-cohort-explorer-julia) — open it in a workspace, prompt for changes, and ship your own version.

More open-source apps: [the Cenius-ai catalog](https://github.com/Cenius-ai) · [showcase index](https://github.com/Cenius-ai/showcase)
