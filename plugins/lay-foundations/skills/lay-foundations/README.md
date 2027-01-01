# /lay-foundations

Reads a project and answers one question: **could a stranger with a fresh
machine and only the README get this running in one sitting?**

Around that question it checks twenty platform layers, such as keeping each
customer's data apart, one place that decides permissions, an audit log,
backups with a tested restore, and a record of every paid call. For each layer
it says whether it is built, has a marked place where it can be added later,
is missing, or was deliberately left out.

This version has one working mode, **check**. A setup mode for new projects
(`/lay-foundations new`) is planned and not built yet.

## How to use it

```
/lay-foundations:lay-foundations check            the project in the current folder
/lay-foundations:lay-foundations check some/path  another project
```

Or ask in plain words: "could a stranger run this project?", "is this repo
ready to share?".

The project must be a git repo, because the scan uses git to tell tracked
files from ignored ones.

## What happens

1. **It says what it is checking**: the repo, branch and commit, and how
   many files git does not track (those are not read).
2. **It works out which packs apply.** Every project gets the core checks.
   Four more packs apply only when a plain fact is true: the project stores
   customer data; people sign in with different rights; it runs as a hosted
   service; it calls paid or AI services. If the project has a `READINESS.md`
   the packs come from there. If not, it looks at the code, then asks you
   four yes-or-no questions, one at a time, each with the answer the code
   suggests. It never switches a pack on or off without you.
3. **A script scans the tracked files** (`scan.sh`) for candidates: machine
   paths, host names, secret-shaped strings, settings nobody documented, CI
   that only runs on a private runner, and, when a pack is on, things like a
   customer table with no organisation column.
4. **It reads the code to judge the candidates.** Each one is opened and
   called real or a false alarm. Then it does a "paper walk": it follows your
   README step by step as a stranger would, without running anything, and
   notes the first step a stranger could not complete.
5. **It marks each of the twenty layers** and gives you one report.

## How to read the report

The answer comes first.

| Part | What it tells you |
|---|---|
| Verdict line | "A stranger could run this today: yes / no / could not tell", and the first thing that would stop them. |
| What was checked and what was not | The commit, the packs, which checks could not run and why. Read this before trusting a clean result. |
| Blockers | Two lists. "Stops a stranger": what would stop them getting it running, or would be unsafe to hand over, ranked by which they would hit first. "Also to fix before sharing": real, but does not stop them, grouped by cause. |
| Pack table | Which packs are on, and why. |
| Layer table | All twenty layers with a mark and the evidence. Five layers have two parts, so there are 25 marks. |
| Drift | Where the code and your `READINESS.md` no longer agree. |
| Decisions for the owner | Questions only you can answer, each with a recommendation. |
| Counts | How many scan candidates there were, and how many were false alarms. |

The marks:

| Mark | Meaning |
|---|---|
| Built | It exists and the features go through it. Always with a file and line. |
| Partly built | It exists and some features go through it, but part is absent. Always with a file and line, and a list of what is missing. |
| Seam | Not built, but there is one marked place where it will plug in. Always with a file and line, and a sentence on why adding it later would not touch the features. |
| Missing | Not built and no seam. |
| Not needed | Your `READINESS.md` says so, with a reason and a date. |
| Could not tell | The evidence is unclear. This is an honest answer, not a polite "missing". |

There is no score and no percentage. A single figure would claim a precision
this kind of check does not have.

## The readiness file

`READINESS.md` in your repo root records what the code cannot show: which
packs are on, and the mark you chose for each layer, with a reason and a date
for everything you decided to leave out. The format is in
[coverage-map.md](coverage-map.md).

If your project has none, the check offers to write a first one from your
answers. It writes it only if you say yes, and it is the only file this skill
ever writes.

## The private overlay

Some things belong to you and not to the project: your server's paths, your
own working notes. The convention this skill checks for is a folder named
`.overlay/` in the project root, listed in `.gitignore`. The project must run
with that folder absent. The scan reports it if the folder is tracked, missing
from `.gitignore`, or needed by a tracked file.

You may also keep a `.private-terms` file (one word or phrase per line, in the
root or in `.overlay/`). The scan then looks for those words in tracked files.
It never prints them in full.

## What it does not promise

- **It does not run your project.** Not the install steps, not the tests, not
  the containers. The paper walk is a reading. A README can read well and
  still fail on a real machine. The real proof is your own CI building the
  project from nothing.
- **It does not fix anything.** It says what the fix would be, in a line.
- **It is not a security audit.** The secret check uses `detect-secrets` if
  it is installed, together with a short built-in list. If it is not
  installed the built-in list is used alone, and the report says the secret
  scan was shallow. `detect-secrets` is given 60 seconds; on a large repo it
  can need much longer. When the limit is reached it is stopped, together
  with the worker processes it started, its partial output is thrown away,
  only the built-in list is used, and the secret check reads
  "partly-checked" with a note that says so. Support for other secret scanners (for example
  `gitleaks`) is a possible follow-up and is not in this version.
- **It sends nothing anywhere.** `detect-secrets` is run with `--no-verify`,
  so it is not allowed to check a found secret against the provider online.
  No project content leaves your machine.
- **A clean report is not a certificate.** It means this check, with these
  limits, found nothing.

## Known weak points

- **The scan is text matching.** It will miss a hard-wired value that is
  built up from pieces, and it raises false alarms (a path in a test fixture,
  a host name in an old comment). That is why every finding is treated as a
  candidate and read by the skill before it reaches the report. The report
  says which kinds of file the scan understood.
- **The paper walk is a reading, not a run.** See above.
- **The customer-data checks assume Postgres and SQL migrations.** Every
  tracked `.sql` file is read as Postgres. SQL written for MySQL or SQLite is
  read the same way, with no warning, and the results for it can be wrong
  both ways. Migrations written in a tool's own format (not SQL) are not
  read, and the table checks then say "not checked". They never say "clean".
- **SQL the reader cannot follow is reported, not passed over.** The reader
  understands comment blocks, psql `\` commands, and migration files with an
  "up" and a "down" half (the `-- migrate:up`, `-- +goose Up` and
  `-- +migrate Up` markers; only the "up" half defines tables). A `.sql` file
  larger than 10 MB, a single statement longer than 200,000 characters, a
  symlinked `.sql` file, and a file that mentions `CREATE TABLE` where the
  reader found no table it understood are listed in a `SKIPPED sql-files`
  line, and the table checks say "partly-checked".
- **The CI check reads GitHub Actions workflows only.** Other CI systems are
  reported as "not checked".
- **"Seam" is a judgement.** The cited file and the one-sentence reason are
  there so that you can disagree.
- **The lists are short.** The scan knows a handful of secret shapes, a
  handful of paid and AI vendors, and the common ways of reading an
  environment variable in Python, JavaScript, Go, Ruby, PHP, Java, shell and
  compose files. Plain `$NAME` reads in shell scripts are not picked up.
- **File names with a colon in them** are split in the wrong place in the
  scan output.
- **File names with a newline or a tab in them** are still searched for
  text, but the checks that go by file name (the key-file check, the
  requirements file, the example env file, CI workflows, SQL migrations) do
  not see them. The scan prints how many there are in a
  `SKIPPED odd-file-names` line. Names with spaces, quotes or backslashes,
  names that start with `-` and names that hold `=` are handled.
- **Files git does not track are not read.** A file you created and never
  added is invisible. The scan counts untracked files that are not ignored
  and reports the count as not scanned.
- **Binary files are not searched.** A file counts as binary when it has a
  zero byte in its first 8000 bytes. The scan decides this itself: a
  project's `.gitattributes` cannot mark a text file as binary to keep it out
  of the checks. Real binary files are counted and reported as skipped.
- **Files left out of the work tree are not searched.** In a sparse
  checkout, or when a tracked file carries git's skip-worktree flag, git
  passes over the file. The scan counts such files and reports them in a
  `SKIPPED sparse-files` line.
- **Submodules are not scanned.**
- **Masking is text matching too.** Every printed line has secret-like
  values and the words of `.private-terms` hidden, but a secret written in a
  form the scan does not know is printed as it is. File names are printed as
  they are, even when one holds a private word. Other gaps are listed in
  [KNOWN-GAPS.md](../../KNOWN-GAPS.md).
- **The real `detect-secrets` tool is not run by this repo's tests.** The
  tests use a stand-in for it, and otherwise pin the built-in list, so that
  results do not depend on the machine. If `detect-secrets` is installed and
  does not run cleanly, the scan uses the built-in list alone and says so.

## Running the scan by hand

The scan is a plain script and can be used without the skill:

```
bash scan.sh /path/to/project --packs customer-data,logins
bash scan.sh --help
```

`--secret-timeout SECONDS` changes how long `detect-secrets` may run (default
60; a whole number, 1 or more). `--secret-scanner builtin` skips it.

`bash scan.sh /path/to/project --info` prints only what the scan is looking
at (repo root, branch, commit, file counts) and runs no check.

It needs bash 3.2 or newer, git, and the standard tools grep, awk, sed, sort,
head, wc, tr, cut, cat and mktemp. Nothing to install. It reads tracked files
only, writes nothing inside the project, and runs nothing from it.

Output is tab separated, one line each:

| Line | Meaning |
|---|---|
| `INFO <key> <value>` | What is being scanned, which packs, which secret scanner. |
| `FINDING <check> <file> <line> <text>` | One candidate, with secret-like values and private words masked. |
| `CHECK <check> <status> <total> <shown> <note>` | One per check. At most 50 findings are printed per check; the true total is always given. |
| `COUNT <check> <top-level folder> <number>` | Only for a check with more than 50 findings: how many there are in each top-level folder, counting all of them. |
| `HINT <pack> <file> <line> <text>` | A sign that a pack may apply. |
| `SKIPPED <what> <count> <why>` | Files the scan did not read. |
| `DONE <findings> <checks not fully run> <SKIPPED lines>` | The last line of a scan that finished. |

A check's status is `ran`, `partly-checked` (some files could not be read),
`not-checked` (it could not run, or it had to skip everything) or `off` (its
pack is off). Only `ran` with a total of 0 means the check found nothing.
`no-row-security`, `unique-no-org` and `counting-id` need an organisation
column, so they skip a table without one. Their note says how many they
skipped; if that is every table, they say `not-checked`.

When a check has more than 50 findings, the 50 shown are chosen, not just the
first 50 by file name: application code first, then build, deploy and config
files, then CI, docs, tests, dot-folders, and generated or baseline files
(lock files, minified files, `.secrets.baseline`) last. No file gets more
than 5 of the places while other files still have findings, and top-level
folders take turns. Nothing is left out of the totals, and the choice is the
same on every run.

Exit status 0 means the scan ran; 2 means it could not run, which is "not
checked", never "clean". A repo with no tracked files gives exit status 2 and
"nothing to check". **Output that does not end with a `DONE` line comes from a
scan that was stopped or failed part way, and none of it is a result.**

### Scanning a project you do not trust

A project's own git settings (`.git/config`) can name commands that git runs
on its behalf. The scan calls git only through one wrapper that switches
these off for every call. The same settings are also placed in the
environment (`GIT_CONFIG_COUNT` and its numbered keys and values), so that a
tool the scan starts inherits them: `detect-secrets` runs git itself. Passing
settings that way needs git 2.31 or newer. With an older git the scan does
not start `detect-secrets` at all, uses the built-in list, and says so.

| Setting | What the scan does |
|---|---|
| `core.fsmonitor` | Switched off. |
| `core.hooksPath` and hooks | Pointed at nothing, and git is told not to rewrite the index (`GIT_OPTIONAL_LOCKS=0`), so no hook has a reason to run. |
| `filter.<name>.clean`, `.smudge`, `.process` | Every filter named in any git config the repo uses is set to nothing. |
| `diff.<name>.textconv`, `.command`, `diff.external` | Set to nothing, and searches run with `--no-textconv`. |
| `core.pager` | The pager is never used (`--no-pager`). |
| `core.sshCommand` | Set to `false`. The scan runs no git command that talks to a network. |
| Fetching (a partial clone with a missing object, `remote.<name>.uploadpack`) | Git is not allowed to fetch at all: `protocol.allow=never`, an empty `GIT_ALLOW_PROTOCOL`, and `GIT_NO_LAZY_FETCH=1` (understood by git 2.45 and newer, and by older builds that carry the same fix). Any one of the three is enough. |
| `core.worktree` | A repo that sets it is refused (exit status 2), because its files live somewhere else. |
| `GIT_DIR`, `GIT_WORK_TREE` and the like in the environment | Unset, so the scan reads the folder it was given. |

What is tested: a test repo sets marker commands for fsmonitor, a filter,
textconv, the pager, the ssh command and a hook, and the tests confirm that
plain `git status` runs a marker and that the scan (full and `--info`) runs
none, also when a stand-in `detect-secrets` runs plain `git` commands of its
own. A second test repo is set up as a partial clone with a missing object
and a marker as its remote's upload command: plain `git status` runs the
marker, the scan does not.

What is **not** protected:

- Anything you run yourself in that project outside the scan (`git status`,
  an editor's git integration, a shell prompt that shows the branch).
- A tool started by the scan that cleans its environment before it runs
  git, or that runs git in some way these settings do not reach. The one
  such tool today is `detect-secrets`, and only its file listing was looked
  at.
- Settings in your own global or system git config that are not on the list
  above (for example a credential helper or an alias). The scan uses none of
  them, but it does not go through your config to prove that.
- Git settings added in a later git version that this list does not know.
- Other systems: this was tested with one git version on Linux only.
- Tracked symlinks: the SQL reader and the binary test skip them, but the
  readers for the example env file, the requirements file and CI workflows
  open a tracked symlink and read whatever it points to.

| Check | Pack | Looks for |
|---|---|---|
| `files-present` | Core | README, licence, example env file, tests, CI workflow, lock file |
| `hard-path` | Core | A home folder, a machine-wide install folder, a drive letter path |
| `hard-host` | Core | IP addresses and full host names in code or config |
| `secret-file` | Core | A tracked env file, key file or credentials file |
| `secret-shape` | Core | Strings shaped like well-known keys and tokens |
| `env-undocumented` | Core | Environment variables the code reads that the example env file does not list |
| `outside-import` | Core | A relative path that climbs above the repo root, a symlink pointing out |
| `ci-runner` | Core | CI jobs tied to a self-hosted runner; no job from a clean checkout; migrations with no sign of a database started in CI (a services image, `docker run`, `docker compose up`, or a database package) |
| `overlay` | Core | `.overlay/` tracked, not ignored, or needed by a tracked file |
| `private-terms` | Core | Words from your `.private-terms` file in tracked files |
| `table-no-org` | Customer data | A table with no organisation column |
| `no-row-security` | Customer data | A customer table without row-level security switched on and forced |
| `unique-no-org` | Customer data | A unique key on a customer table that leaves the organisation out |
| `superuser-login` | Customer data | A connection string, compose file or script that logs in as the database superuser |
| `counting-id` | Customer data | A customer table keyed by a counting sequence |
| `scattered-permission` | Logins and roles | Role or permission tests spread over several files (a count per file) |
| `no-backup-doc` | Hosted | No document that covers both backup and restore |
| `direct-vendor-call` | Paid and AI | Paid or AI vendor calls spread over several files (a count per file) |

## Tests

`plugins/lay-foundations/tests/run.sh` runs the scan on four small invented
projects and compares the findings with expected lists. The four projects
read like real ones: what is planted in each, and why, is written down in
`tests/FIXTURES.md` and nowhere inside the projects themselves.

The failure paths are tested with stand-in tools placed first on `PATH`: a
git whose searches fail, a git that stops the scan part way, an awk that
fails on the SQL step, and a stand-in `detect-secrets` (one that reports a
finding and records how it was called, one that fails).

Every planted defect has a clean twin where the same check must stay silent.
`tests/mutation-check.sh` breaks the scan in one place at a time and confirms
the tests notice.

The skill's own judgement (the reading steps) cannot be unit tested. Read its
reports with that in mind.
