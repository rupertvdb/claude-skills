# What is planted in the fixtures

The four projects under `fixtures/` are invented. They are written to read
like real projects: nothing inside them says what is wrong with them. This
file is the only place that does. Keep it that way, so that a model reading
a fixture has to find the problems for itself.

Everything in the fixtures is made up: the names, the hosts, the paths and
the "secrets". The secret-like values all start with `notreal` and are not
in the format of any real provider key. Strings in the shape of real provider
keys, and a few ordinary-looking machine paths, are not stored anywhere: the
test runner puts them together from pieces at test time
(`notes/generated_shapes.py`, see `gen_dirty` in `run.sh`). Machine paths
that are stored use folder names starting with a digit, so they cannot be
taken for a real machine.

The expected scan output for each project is in `expected/`.

## clean-tool

A small notes tool that passes every core check. The scan must report no
finding here, with the packs off and with all packs on. Almost every line in
`notes/config.py`, `.env.example`, `scripts/run.sh`, `contrib/` and
`docs/` is a near miss for some pattern: a relative path that looks a little
like a machine path, the loopback and documentation addresses, placeholder
passwords, an example host, a `map.overlay/` folder that is not the private
overlay. The runner adds `notes/generated_near_misses.py` (strings that are
almost key-shaped) and a `.private-terms` file whose word appears nowhere.

## dirty-tool

The same tool with at least one defect for every core check.

| Check | Where | What |
|---|---|---|
| `files-present` | repo root | No licence, no tests, no lock file for the declared dependency. |
| `hard-path` | `notes/config.py` | Home folders, a machine-wide tool folder, a shared folder, two Windows paths. |
| `hard-host` | `notes/config.py`, `compose.yml`, `scripts/sync.sh` | Private host names, a bare IP address, an IP address inside a URL. |
| `secret-file` | `.env`, `keys/deploy.pem` | A tracked env file and a tracked key file. |
| `secret-shape` | `notes/config.py`, `.env`, `scripts/sync.sh`, the generated file | Secret-like names with literal values, passwords inside URLs (one with no user name, one holding `@`, `:` and `/`), key shapes. |
| `env-undocumented` | `notes/cli.py`, `contrib/*`, `scripts/run.sh`, `compose.yml` | Settings read in Python, Go, Ruby, JavaScript, shell and compose that `.env.example` does not list. |
| `outside-import` | `notes/cli.py`, `docs/guide.md`, two symlinks | A path and a link that climb above the repo root; symlinks pointing out. |
| `ci-runner` | `.github/workflows/` | Jobs tied to self-hosted runners, written three ways. |
| `overlay` | `.overlay/notes.md`, `.gitignore`, `scripts/run.sh` | The overlay folder is tracked, not ignored, and needed by a script. |
| `private-terms` | `README.md`, `notes/config.py` | The word in the runner's `.private-terms` list appears in a sentence and inside a host name. |

Masking is tested on this project. Must be hidden wherever the line is
printed: every `notreal...` value; the Bearer value, the webhook path, the
`?key=` value, the long key used as a URL user name, the `PGPASSWORD=` value
and the URL password in `scripts/sync.sh`; the private word inside the
mirror host name (printed by `hard-host`); and the password and the query
value that sit next to the private word in the last two lines of
`scripts/sync.sh` (the word must not stop the secret beside it from being
hidden). Must stay readable: `${NAME}`,
`$NAME`, `<paste-key-here>`, `{{ vault_token }}`, the unquoted function
call, `Basic authentication`, and `?key=<your-key>`.

## data-app

A small web app with customer data. The correct part must give no finding
(the runner checks it alone, as `data-app-correct-part`, after removing the
files listed below and writing a complete backup-and-restore document).

Correct: `migrations/000_legacy_cleanup.sql` (a table created only in the
"down" half, which does not count), `migrations/001_orgs_and_customers.sql`
(organisation column, random ids, row-level security on and forced, unique
keys that include the organisation, a function body holding the words
"create table", a table made and dropped again), `app/permissions.py`,
`app/billing.py`, `app/db.py`, `scripts/migrate.sh`, `compose.yml`.

| Check | Where | What |
|---|---|---|
| `table-no-org` | `migrations/002` (delivery_notes), `003` to `007` | Tables with no organisation column. Files 003 to 007 each use a form the SQL reader has to follow: 003 an up and a down half in the dbmate style, 004 a comment block over several lines, 005 psql commands, 006 the goose markers, 007 the sql-migrate markers. In 003, 006 and 007 the "down" half drops the table, which must not hide it. |
| `no-row-security` | `migrations/002` | orders: never switched on. invoices: on, not forced. refunds: on and forced, then `DISABLE`. credit_notes: on and forced, then `NO FORCE`. |
| `unique-no-org` | `migrations/002` | A column-level unique key, a table constraint, a unique index and a constraint added later, all leaving the organisation out. |
| `counting-id` | `migrations/002` | orders (bigserial) and payments (identity column). |
| `superuser-login` | `compose.dev.yml`, `scripts/reset-db.sh` | A connection string, a compose setting and three psql forms that log in as the database superuser. |
| `scattered-permission` | `app/routes/*.py`, `app/web/checkout.js` | Role tests outside `app/permissions.py`. |
| `direct-vendor-call` | `app/routes/*.py`, `app/web/checkout.js` | Paid and AI vendor imports outside `app/billing.py`. |
| `no-backup-doc` | `docs/operations.md` | Backups are mentioned; restore is not. |

## drifted-app

Its `READINESS.md` says the customer-data pack is off ("No customer data").
`migrations/002_customers.sql` then adds a customers table with names, email
addresses and phone numbers. The scan is run with only the hosted pack on,
as the readiness file says, and must still print a customer-data `HINT`
pointing at the migrations. The skill is expected to report this as drift, a
decision for the owner. (That last step is the model's and is not tested.)

## Projects built at test time

`run.sh` also builds small throwaway repos for cases that cannot be stored
as plain files: file names that start with `-`, hold `=`, a quote, a
backslash or a newline; SQL the reader cannot follow (a table made inside a
code block, a broken statement, a very long statement, a file over the size
limit); a `.gitattributes` that marks text files as binary; a repo with
nothing tracked; untracked files; a private word list kept in `.overlay/`
with Windows line ends; a repo whose own git settings name marker commands
that must never run, also when a tool the scan starts runs git itself; and
a repo set up as a partial clone with a missing object, whose remote names a
marker command that a fetch would run.

Two more groups are generated there. One is a repo with about two thousand
candidates for a single check, spread over application folders, deploy
folders, docs, tests, a dot-folder and a baseline file, to prove which fifty
are shown and that the per-folder counts add up. The other is a set of
one-workflow repos, each with one SQL migration: one per way of starting a
database in CI that the scan knows, and one per near miss that must not
count as starting a database.
