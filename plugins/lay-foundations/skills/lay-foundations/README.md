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

1. **It says what it is checking**: the repo, branch and commit.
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
| Blockers for a stranger | Ranked by which one they would hit first, each with file, line and a one-line fix. |
| Pack table | Which packs are on, and why. |
| Layer table | All twenty layers with a mark and the evidence. |
| Drift | Where the code and your `READINESS.md` no longer agree. |
| Decisions for the owner | Questions only you can answer, each with a recommendation. |
| Counts | How many scan candidates there were, and how many were false alarms. |

The marks:

| Mark | Meaning |
|---|---|
| Built | It exists and the features go through it. Always with a file and line. |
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
- **It is not a security audit.** The secret check uses `gitleaks` or
  `detect-secrets` if one is installed, together with a short built-in list.
  If neither is installed it uses the built-in list alone, and the report
  says the secret scan was shallow.
- **It sends nothing anywhere.** Neither scanner is allowed to check a found
  secret against the provider online: `detect-secrets` is run with
  `--no-verify`, and `gitleaks` only matches patterns (it is run on the
  working folder with its report redacted). No project content leaves your
  machine.
- **A clean report is not a certificate.** It means this check, with these
  limits, found nothing.

## Known weak points

- **The scan is text matching.** It will miss a hard-wired value that is
  built up from pieces, and it raises false alarms (a path in a test fixture,
  a host name in an old comment). That is why every finding is treated as a
  candidate and read by the skill before it reaches the report. The report
  says which kinds of file the scan understood.
- **The paper walk is a reading, not a run.** See above.
- **The customer-data checks assume Postgres and SQL migrations.** Migrations
  written in a tool's own format are not read. On another stack those checks
  report "not checked". They never report "clean".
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
- **File names with a newline, a double quote or a backslash in them** are
  still searched for text, but the checks that open a file by its name (the
  requirements file, the example env file, CI workflows, SQL migrations) skip
  them. Names with spaces, names that start with `-` and names that hold `=`
  are handled.
- **Submodules are not scanned.**
- **The `gitleaks` and `detect-secrets` paths are not covered by this repo's
  tests.** The tests pin the built-in list so that results do not depend on
  the machine. The `gitleaks` path has not been run at all. If an installed
  scanner does not run cleanly, the scan falls back to the built-in list and
  says so.

## Running the scan by hand

The scan is a plain script and can be used without the skill:

```
bash scan.sh /path/to/project --packs customer-data,logins
bash scan.sh --help
```

It needs bash 3.2 or newer, git, and the standard tools grep, awk, sed, sort,
head, wc, tr and mktemp. Nothing to install. It reads tracked files only,
writes nothing inside the project, and runs nothing from it.

Output is one tab-separated line per finding: check name, file, line, matched
text with secret-shaped values masked. Each check prints at most 50 findings
and always prints the true total. Exit status 0 means the scan ran; 2 means it
could not run, which is "not checked", never "clean".

| Check | Pack | Looks for |
|---|---|---|
| `files-present` | Core | README, licence, example env file, tests, CI workflow, lock file |
| `hard-path` | Core | A home folder, a machine-wide install folder, a drive letter path |
| `hard-host` | Core | IP addresses and full host names in code or config |
| `secret-file` | Core | A tracked env file, key file or credentials file |
| `secret-shape` | Core | Strings shaped like well-known keys and tokens |
| `env-undocumented` | Core | Environment variables the code reads that the example env file does not list |
| `outside-import` | Core | A relative path that climbs above the repo root, a symlink pointing out |
| `ci-runner` | Core | CI jobs tied to a self-hosted runner; no job from a clean checkout; migrations with no database in CI |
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
projects and compares the findings with expected lists:

| Fixture | Built to show |
|---|---|
| `clean-tool` | A tiny command-line tool that passes every core check. The scan must report nothing. |
| `dirty-tool` | The same tool with planted defects for every core check. |
| `data-app` | Migrations with correct customer tables, next to planted defects for every pack check. |
| `drifted-app` | A `READINESS.md` that says "no customer data", next to a migration that adds a customers table. |

Every planted defect has a clean twin where the same check must stay silent.
`tests/mutation-check.sh` breaks the scan in one place at a time and confirms
the tests notice.

The skill's own judgement (the reading steps) cannot be unit tested. Read its
reports with that in mind.
