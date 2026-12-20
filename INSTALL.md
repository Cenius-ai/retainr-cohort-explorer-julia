# Installing Retainr Cohort Explorer

Two ways in: the one-shot script, or the numbered manual steps. Both end with the
same state — dependencies installed, schema created, demo data seeded — and neither
starts the web server.

## Prerequisites

| Requirement | Why | Check |
| --- | --- | --- |
| Julia 1.10 or newer | The app, the tests and the seed script are all Julia | `julia --version` |

Everything else ships with the project's Julia dependencies — SQLite is provided
by the `SQLite.jl` artifact, the HTTP server by `Genie.jl`/`HTTP.jl`, and the fonts
are committed as `.woff2` files in `public/fonts/`.

Install Julia from <https://julialang.org/downloads/> or your package manager. There
is **no** system-level dependency to install for Retainr itself, and `install.sh`
never runs `sudo`, `apt`, `brew` or any other system package manager.

## Option A — one-shot script

```bash
bash install.sh
```

What it does, in order:

1. `julia --project=. -e 'using Pkg; Pkg.instantiate()'` — resolve and install
   dependencies from the committed `Manifest.toml`.
2. `julia --project=. -e 'using Pkg; Pkg.precompile()'` — pay the compile cost here
   so the first request is fast.
3. `julia --project=. bin/seed.jl` — create the SQLite schema and insert the demo
   accounts and cohorts.
4. Print the start command and exit.

It is safe to re-run: every step is idempotent.

## Option B — numbered manual steps

1. **Install dependencies**

   ```bash
   julia --project=. -e 'using Pkg; Pkg.instantiate()'
   ```

   This needs network access to the Julia package registry the first time. After
   this step the app runs fully offline.

2. **Precompile** (optional but recommended — it moves several minutes of work out
   of the first request)

   ```bash
   julia --project=. -e 'using Pkg; Pkg.precompile()'
   ```

3. **Create the schema and seed the demo workspace**

   ```bash
   julia --project=. bin/seed.jl
   ```

   This creates `data/retainr.db` (override with `RETAINR_DB_PATH`), applies
   `db/schema.sql`, and inserts:
   - `cenius@cenius.ai` / `cenius` (username `cenius`) with 12 cohorts across 6
     acquisition channels;
   - `growth@retainr.app` / `growth-demo-2024` with 3 cohorts in its own isolated
     workspace.

   It prints what it did and exits — it never binds a port. `bash bin/seed.sh`
   runs exactly the same step.

4. **Run the app** (separate step, foreground)

   ```bash
   bash bin/serve.sh
   # or, equivalently:
   PORT=8000 julia --project=. app.jl
   ```

   The server prints `[Retainr] listening on 0.0.0.0:8000` and blocks. Open
   <http://localhost:8000> and sign in as `cenius@cenius.ai` / `cenius`.

5. **Run the tests**

   ```bash
   julia --project=. -e 'using Pkg; Pkg.test()'
   ```

## Running the app without installing first

`app.jl` creates the schema and seeds the demo workspace on the way up when the
database is empty, so this alone gets you a populated app:

```bash
julia --project=. app.jl
```

You only need the explicit seed step when you want to run it separately (for
example in a deploy pipeline that seeds once and restarts the server often).

## Configuration

No configuration is required. The app reads every value from the environment with a
working default, so it boots with **no `.env` file present**. To change something:

```bash
cp .env.example .env    # then edit
```

Retainr loads `.env` from the project root at startup (real environment variables
always win), so a copied-and-edited file is enough. You can equally export the
values in your shell or set them in your process supervisor:

```bash
PORT=9000 RETAINR_DB_PATH=/var/lib/retainr.db julia --project=. app.jl
```

| Variable | Default | Notes |
| --- | --- | --- |
| `PORT` | `8000` | HTTP port |
| `HOST` | `0.0.0.0` | Bind address; keep `0.0.0.0` so the app is reachable from outside the process |
| `RETAINR_DB_PATH` | `data/retainr.db` | SQLite file; the parent directory is created automatically |
| `RETAINR_SEED_ON_BOOT` | `true` | Seed the demo workspace when it is empty |
| `RETAINR_COOKIE_SECURE` | `false` | Set `true` only behind HTTPS, otherwise the session cookie is dropped over plain HTTP |

## Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| `julia: command not found` | Julia not installed or not on `PATH` | Install Julia 1.10+ and re-open the shell |
| `Address already in use` | Something already holds the port | `PORT=8001 bash bin/serve.sh`, or `bash bin/stop.sh` to stop a leftover Retainr process |
| Login says the credentials did not match | The database was seeded with a different password | Re-run `julia --project=. bin/seed.jl` — it resets the demo password to `cenius` |
| A fresh checkout shows an empty dashboard | `RETAINR_SEED_ON_BOOT=false` and no seed run | Run `julia --project=. bin/seed.jl` |
| First request takes several seconds | Precompilation was skipped | `julia --project=. -e 'using Pkg; Pkg.precompile()'` |
