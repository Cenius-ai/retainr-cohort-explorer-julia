# Using Retainr Cohort Explorer

A walkthrough of every screen, in the order a new analyst would meet them.

## 1. Sign in

Open <http://localhost:8000>. You land on the sign-in card.

- Sign in with the demo analyst: **`cenius@cenius.ai` / `cenius`** (the credential is
  printed on the card — there is no reason to guess).
- Or create your own workspace at `/signup`. Emails are validated, passwords must be
  at least 8 characters, and both messages appear inline under the field that failed.

The session is a server-side row referenced by an `HttpOnly`, `SameSite=Lax` cookie.
"Sign out" in the top-right deletes the row and clears the cookie, so the back button
cannot resurrect the session.

## 2. Dashboard (`/`)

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

**Churn by acquisition channel.** Weighted week-1 churn: pooled retained users over
pooled cohort size, per channel. The bars are sorted worst-first, and the table
underneath gives the cohort count and signup volume behind each bar — a channel with
one small cohort is visibly different from a channel with four big ones.

**Recent cohorts.** The six most recent signup weeks with their week-1 and week-4
retention, each linking to its detail page.

A brand-new workspace has no cohorts: the dashboard then shows an empty state that
points at "Create your first cohort" and "Import a CSV" instead of a table of
nothing.

## 3. Cohorts (`/cohorts`)

The full table: cohort, channel, signup week, size, week-1 and week-4 retention,
latest recorded week, and week-1 churn (highlighted in red above 60%). Filter by
channel with the chips above the table; filter again with "All" to clear it. Every
row has **Open** and **Edit** actions.

## 4. Create a cohort (`/cohorts/new`)

Two panels:

- **Cohort details** — name, acquisition channel (a native select: Organic Search,
  Paid Search, Content, Social, Referral, Product Hunt, Partner), signup week (any
  date in the week; it is stored as that week's Monday), cohort size.
- **Retained users by week** — number inputs for weeks 0–8. Leave a week blank to
  skip it; leave week 0 blank and it defaults to the cohort size, because week 0 is
  by definition 100% of the cohort.

Validation is server-side and inline: a size of 0, a retained count larger than the
cohort size, a missing name or an unparseable week all keep you on the form with the
values you typed and a message under the offending field. Nothing is written until
everything is valid.

On success you land on the new cohort's detail page, and it is immediately visible in
the matrix and the cohort list. Reload — it is still there, because it is a row in
SQLite, not client state.

## 5. Cohort detail (`/cohorts/:id`)

- **Retention curve** — a server-rendered SVG line chart: percentage axis 0–100%,
  one tick per recorded week, filled data points with tooltips (`W3: 42.1% (522
  users)`), and a legend carrying the cohort name, its channel and its signup week.
  A cohort with no recorded weeks shows an empty state with an "Add retention weeks"
  action instead of an axis with no line.
- **Summary** — week-1 retention, week-4 retention, the latest recorded week, and
  week-1 churn, each with the underlying user count.
- **Weekly values** — every recorded week with retained users, percentage of cohort
  and week-over-week change.
- **Delete** — asks for confirmation in the browser and deletes the cohort *and* its
  retention rows (`ON DELETE CASCADE`). The confirmation is progressive enhancement:
  without JavaScript the form still submits.

## 6. Edit a cohort (`/cohorts/:id/edit`)

Same form, prefilled with the stored values including every recorded week. Saving
replaces the weekly set: a week you blank out is removed. The signup week, channel
and size can all change, and the detail page, matrix and churn numbers update
immediately because they are computed from the stored rows on every request.

## 7. Import a cohort CSV (`/upload`)

Three steps, and nothing is written until the third:

1. **Choose a file.** Download the template first if you like — it is produced by the
   app from the same column definitions the parser validates against.
2. **Preview.** The file is parsed in memory, every row is validated, and a preview
   table shows what will be created — cohort name, channel, signup week, size,
   week-1 retained users, and the weeks that were detected. Rows with problems are
   listed with their line number (missing columns, a non-date `signup_week`, a size
   of 0, a retained count above the cohort size). If there is even one error, the
   whole file is rejected and nothing is imported.
3. **Confirm.** "Import N cohorts" writes every cohort and its retention weeks in a
   single transaction. You land on the cohort list with the new rows at the top.

The parsed preview is held server-side against a one-time token bound to your
session, so confirming is a second request rather than a hidden field carrying the
data — and a token from another account cannot be redeemed.

Cap: 2 MB and 500 rows per file. Columns may appear in any order, and a UTF-8 BOM or
CRLF line endings are fine.

## 8. Workspace isolation

Accounts do not share data. Every cohort query is scoped by the signed-in user's id
in the SQL statement itself, so opening another analyst's cohort URL returns a
friendly 404 — the record is neither listed nor readable, and delete/update attempts
on it are refused the same way.

Try it: sign in as `growth@retainr.app` / `growth-demo-2024`, then visit
`/cohorts/1`. You get "Not found", and the demo analyst's cohort is untouched.

## 9. Where the data lives

Everything is in one SQLite file, `data/retainr.db` by default. Back it up by copying
it; delete it to start over (the next boot re-creates the schema and re-seeds the
demo workspace when `RETAINR_SEED_ON_BOOT` is not `false`).
