# lay-foundations: known gaps

Things the scan (`skills/lay-foundations/scan.sh`) is known to miss or get
wrong, kept here as follow-ups. None of them makes the scan report a check as
clean when it could not run; each one is a case where a check runs and does
not see something. The one to watch is `no-row-security`: its 0 can hide
tables it skipped (see its row below).

## Checks that miss a form or report too much

| Check | What it misses or gets wrong |
|---|---|
| `outside-import` | A climb written as `./../..`, and a climb built in code, such as `join(__dirname, "..", "..")`. |
| `overlay` | A use of the overlay folder built in code, such as `os.path.join(".overlay", ...)`. |
| `env-undocumented` | Destructured reads (`const { NAME } = process.env`), and reads in Rust and C#. |
| `private-terms` | A private word in a file name. Only file contents are searched. A file name is also printed as it is in every finding, even when it holds a private word. |
| `secret-shape` | A password inside a URL when the password holds a slash. (It is still masked wherever the line is printed.) |
| Table checks | SQL written for MySQL or SQLite. Every tracked `.sql` file is read as Postgres, with no warning, and the results can be wrong both ways. |
| Table checks | `CREATE TABLE ... OF type` and other forms with no column list are reported as "could not be read" instead of being understood. |
| Table checks | Migrations that are not SQL files: Alembic and other Python migrations, and any tool's own JavaScript or Ruby migration files. The check's note says so. A project that keeps its schema only in such files gets "not checked" for every table check. |
| Table checks | When several SQL files could not be read, only the first three are named in the `SKIPPED sql-files` line; the rest are counted ("and N more"). |
| `env-undocumented` | Settings declared as fields of a settings class (a class whose field names are read from the environment by a library) are not seen as environment reads. |
| `scattered-permission` | A chat message role (`role == "user"`, `role == "assistant"` in code that talks to an AI model) is counted as a permission test. |
| `secret-shape` | A secret that only the masking recognises (a Bearer value, a webhook path, a key-like query value) on a line found by `hard-host` is masked there but is not listed as a `secret-shape` finding. |
| `secret-shape` | `detect-secrets` rarely finishes inside the default 60 seconds on a repo of several thousand files. The scan then says so and uses the built-in list; a longer `--secret-timeout` is the way to get the full scan. |
| `ci-runner` | Whether CI starts a database is a guess from text: a services image, `docker run`, `docker compose up`, a database package installed or started. A database started any other way (a custom action, a script in the repo) is reported as "found no sign". |
| `no-row-security`, `unique-no-org`, `counting-id` | A table with no organisation column is skipped, and the check's note does not say so. If every table lacks the column, all three print `ran` with 0 findings although no table was looked at. Such tables are listed under `table-no-org`; read that list before treating the 0 as a pass. |
| `table-no-org` | A temporary table (`CREATE TEMP TABLE`) is reported like a real one. |
| `overlay` | A missing `.overlay/` line in `.gitignore` is reported even when the project has no `.overlay/` folder and may never want one. |
| `superuser-login` | It runs only when the customer-data pack is on, although an app that logs in as the database superuser is also evidence for the core layer on security basics. |
| `HINT` lines | A `CREATE TABLE` inside an SQL comment, and an import used only for its types (`import type ... from "openai"`), both count as a sign that a pack may apply. |

## Masking

- Masking is text matching. A secret in a form the scan does not know is
  printed as it is. Known cases: an unquoted value after a secret-like name
  that reads as code (`password=abc.def`, `token=word(`) outside the secret
  check; a URL password that is all digits and is followed by a slash
  (`scheme://user:1234/x@host`); a `Basic` or `Bearer` value shorter than
  eight characters.
- Over-masking also happens: a URL with a port and an `@` later in its path
  can lose part of the path to `****`.

## Files

- Tracked symlinks are followed when the scan opens the example env file,
  the requirements file and CI workflows by name. (The SQL reader and the
  binary test skip symlinks.)
- A file name with a colon in it is split in the wrong place in the output.
- A text file that the project marks as binary and whose name holds a quote,
  backslash, tab or newline is not searched. It is counted in a
  `SKIPPED marked-binary-odd-names` line.
- Files with a newline or tab in the name are searched for text but are not
  seen by the checks that go by file name. They are counted in a
  `SKIPPED odd-file-names` line.

## The skill

- With more than 50 candidates in one check, only 50 are printed and judged,
  application code first. The skill says so in the report; it does not page
  through the rest. On a very large repo that is a small sample: one run
  judged about 400 of 21,000 candidates.
- The skill does not say how deeply to judge a few hundred candidates, so two
  runs may put different effort into the same list.
- "Partly built" separates little on a large, mature project: one run gave it
  to 20 of 26 parts. The list of what is missing is the useful part there,
  not the mark.
- The scan can run twice, once with no packs and once with the packs the
  answers turned on. On a repo of several thousand files each run takes about
  a minute.
- When a pack is recorded as off but looks needed, the skill does not say
  whether its layers show the recorded mark or the mark from the extra scan,
  or how to count candidates across the two scans.
- Drift covers a pack that is off but looks needed, not the opposite: a pack
  recorded as on with no sign of it in the code.
- The map gives no acceptable seam for the first part of layer 13 (logs),
  although a readiness file can record one.
- The map does not say whether a placeholder legal page counts as a seam for
  the first part of layer 20.
- The reading steps (false-alarm check, paper walk, layer marks) are done by
  the model and have no automated test.

## Not tested

- macOS and BSD tools, and bash 3.2. The scripts avoid GNU-only options on
  purpose, and the tests pass with gawk, mawk and busybox awk on Linux, but
  nothing was run on another system.
- The real `detect-secrets` tool. The tests use a stand-in.
- Other secret scanners (for example `gitleaks`) are not supported.
