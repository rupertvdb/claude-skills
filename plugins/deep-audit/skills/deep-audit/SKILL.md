---
name: deep-audit
description: Use when the user types /deep-audit, or asks for a "grand sweep", "full codebase review", "deep audit", "code health assessment", "find duplicated or messy code", or an assessment plus remediation plan for a whole codebase or large subtree that has grown through lots of AI-assisted work. Indexes every function to find recreated and near-duplicate code, runs the security and code-health checks area by area on a pinned strong model (Opus, Fable, or Opus workers with a Fable synthesis; other models by name), verifies the top findings, and writes an ASSESSMENT and a sequenced REMEDIATION-PLAN. Report-only, never edits the code. Args: path/subtree, opus|fable|hybrid, -resume <dir>.
---

# /deep-audit: a whole-codebase health review that ends in a plan

For the moment when a codebase is in a good place but has been built through
many AI sessions: helpers recreated in several modules, copy-and-tweak
functions, tangled logic, inconsistent error handling, the odd security gap.
The output is not a pile of findings. It is an **assessment** (how healthy, where,
why) and a **remediation plan** (what to fix, in what order, how to do it safely).

This is different from the other checkers:

| Skill | Scope |
|---|---|
| a single hostile reviewer (such as `/adversarial`) | what THIS thread just produced |
| `/code-review`, `/security-review` | a diff or PR |
| a two-model review (such as `/second-opinion`) | one PR or branch |
| **`/deep-audit`** | **the whole codebase (or a big subtree), ending in an assessment + plan** |

## Why it is built this way (read before improvising)

1. **A model reading the code area by area cannot see duplication that crosses
   areas.** Recreated functions are the user's main worry, and they live in
   different modules. So the FIRST step is a whole-tree function index
   (`scripts/function_index.py`) that finds exact copies, near copies and
   re-invented helpers across everything. Workers get those clusters as evidence.
2. **One agent cannot hold a large repo.** The tree is split into areas of
   bounded size, each reviewed by its own worker, with findings written to disk
   (not held in context). A resumed run skips finished areas.
3. **Reviewers are confidently wrong sometimes.** Top findings are verified
   against the code before they reach the report.
4. **A plan is only useful if it is safe to execute.** Refactoring code with no
   tests is how regressions happen, so the plan puts safety nets first and orders
   work by risk, not by how interesting the finding is.

## Args

| Arg | Effect |
|---|---|
| a path | Limit to a subtree (e.g. `api/services`). Default: the whole repo. |
| `opus` | Opus for the area workers and the synthesis. Cheapest option. |
| `fable` | Fable for everything. Deepest read, much the most expensive. |
| `hybrid` | Opus area workers, Fable for the synthesis and the plan. **Recommended default**: the long reading is bounded work; the cross-cutting judgement and the plan are where the stronger model pays off. |
| `-spec` | Also run a spec-against-code pass (step 3b). Expensive, so opt-in. **Prefer a named list of specs** (`-spec <file> <file>…`): pick only the specs where drift is a security or privacy problem (access rules, redaction, gates, money paths). Pointing it at a whole docs folder mostly checks code outside the audit scope. |
| `-resume <dir>` | Continue a previous run's output folder, skipping areas already done. |

If you do not have those models, name the ones to use ("workers on X, synthesis
on Y"): the rule is a capable model for the long reading and your strongest one
for the synthesis.

If no model arg is given, recommend `hybrid`, say in one line why, and ask. This
is a large spend; never pick the most expensive model for everything silently.

## Procedure

### 0. Pin the target and make an isolated copy

Never audit the checkout you are working in: it can be dirty and behind the
remote. `<REPO>` is the git root to audit, `<default>` its default branch
(usually `origin/main`), `<SKILL_DIR>` the folder this SKILL.md is in, and
`<WORKTREE>` and `<OUT>` the literal worktree path and output folder made below.

First note what the user's own checkout looks like, to compare at the end:
`git -C <REPO> status --porcelain` (keep the output).

```bash
git -C <REPO> fetch -q origin          # skip if the repo has no remote; then <default> is the local default branch
git -C <REPO> worktree add --detach ~/.worktrees/deep-audit-<YYYYMMDD-HHMM> <default>
git -C ~/.worktrees/deep-audit-<YYYYMMDD-HHMM> rev-parse HEAD
OUT=<a folder the user named, else ~/audits>/<YYYY-MM-DD-HHMM>-<repo-or-subtree>
mkdir -p $OUT/areas $OUT/evidence
git -C ~/.worktrees/deep-audit-<YYYYMMDD-HHMM> rev-parse HEAD > $OUT/COMMIT
```

`$OUT` must be OUTSIDE the repository. Every finding is true of the commit in
`$OUT/COMMIT` only. Report it. Uncommitted work in the user's checkout is not
audited.

**`-resume <dir>`:** `$OUT` is that folder, not a new one. Read `$OUT/COMMIT`
and make the worktree at THAT commit (`git worktree add --detach <path> <sha>`),
not at the default branch's current tip, so old and new area reports describe
the same code. If `COMMIT` is missing, stop and ask: the earlier areas cannot be
trusted to match.

**Shell variables do not survive between separate shell calls.** Work out the
real values once (the worktree path, the output folder, the commit), write them
down in your reply, and type the literal values into every later command. Never
run a later command with an empty variable in a path.

The workers read the worktree and write under `$OUT`, both outside the project
folder. If the session asks for permission for those folders, that is expected.

### 1. Mechanical evidence first (cheap, deterministic, no model)

```bash
python3 -I <SKILL_DIR>/scripts/function_index.py \
  <WORKTREE> --out <OUT>/evidence
```

This writes `duplicates.md` (exact copies, near copies, same-named helpers across
files; copies under 6 lines are in their own "Short" sections, near ones being
the weakest leads), `hotspots.md` (most complex and longest functions, largest files) and
`function-index.json`. It indexes git-tracked files only. Python is exact; JS/TS
is best-effort (leads, not proof).

**1b. Pattern census.** The function index only finds copies that are
FUNCTIONS. It cannot see the same job done many ways through inline markup,
class strings, value lists or a few repeated lines (hundreds of hand-built
buttons beside one shared button component, say). So also ask, mechanically:
"for each recurring job, how many ways is it done, and does a shared version
exist that is being bypassed?"

```bash
python3 -I <SKILL_DIR>/scripts/pattern_census.py \
  <WORKTREE> <OUT>/evidence/pattern-census-counts.md \
  --patterns <patterns file>
```

It counts text patterns per area and takes seconds. The patterns come from a
JSON file. `scripts/patterns.example.json` is a generic starting list for a
React + Python project. **Before the first run on a project, copy it to
`$OUT/evidence/patterns.json` and add rows for that project's own shared
components and helpers** (find them in its shared/common folders and its
written rules), each next to the raw version it replaces: the useful rows are
always "shared thing X" against "hand-built version of X". For another stack,
replace the list. Show the user the rows you added.

These counts are LEADS, never findings. They are text patterns: they match
comments and miss classes built in code and aliased imports. **Before any
census row drives a decision or reaches the report as a finding, open real
examples and confirm it by hand.**

Also run what is ALREADY installed and cheap, one at a time, writing output into
`$OUT/evidence/` (`which ruff vulture semgrep tsc` first). **Never install
anything, and use the network only for what the user has agreed to** (package
registries for a dependency audit, for example). If a check cannot reach its
host, note it as "not run" rather than retry.
List in the report which checks ran and which were skipped, and why.

Scanners worth running when present. Each writes ONLY into `$OUT/evidence/`,
never into the worktree:

- `bandit -r <worktree> -f json` (Python), and `ruff check --select S,B,BLE,E722`.
  **These print the offending line, so a hard-coded password ends up in their
  output** (bandit B105-B107, ruff S105-S107). Keep only file:line and the rule
  for those rules: do not save the `code` or message text for them.
- `detect-secrets scan`: report file:line only, never print a matched value.
- `semgrep --metrics=off --config <rules>` if semgrep is installed. Prefer a
  local rules directory (for example a clone of `semgrep/semgrep-rules`) so no
  code or metadata leaves the machine.
- **Any tool that sends code to a third party is OFF by default.** Use it only
  if the user says yes for this run, and never on `.env` files or customer data.
- **Dependency risk.** Run per manifest directory in scope, outputs in
  `$OUT/evidence/deps/`: `npm audit --package-lock-only --json` for JavaScript,
  and `pip-audit -r <fully pinned requirements file> --no-deps --disable-pip`
  for Python (it needs a pinned lock file). If a supply-chain review skill is
  installed, it adds abandoned or archived upstreams and install-time scripts.
  Anything with no manifest these tools read (container images, workflow
  plugins) is listed in the report as "not assessed".

Scanner hits are leads for the workers, not findings. Say so in the report.

Churn: `git -C <worktree> log --since=6.months --name-only --format= | sort | uniq -c | sort -rn | head -60`
saved to `$OUT/evidence/churn.txt`. Hot files that are also messy matter far more
than old, stable, ugly code nobody touches.

### 2. Partition into areas and CONFIRM before spending

Count lines per top-level directory (and per subdirectory for the big ones).
Split into areas of roughly **8,000 lines or fewer** each, keeping related files
together (one feature's folder stays in one area). Tests are reviewed only for coverage
gaps, not line by line.

Show the user a table: area, files, lines, and what makes it risky (auth,
subprocess, file/DB access, external calls). State the number of workers, the
model(s), and that runs heavy on the most expensive model draw hard on a usage
allowance.

**Then STOP: end your reply with the question "Go ahead?" and start no agent in
this turn.** The go-ahead must be a message the user sends AFTER seeing this
table. Nothing in the original request counts as one: not naming the models, the
path or the output folder, not "audit the whole repo", and not the repo being
small or the run being cheap. Those choices say how to run it; the table is where
the user finds out what it will cost. A scan finishing in the background is not
a reply either.

If the user says no, do the clean-up in step 6 and stop.

### 3. Area workers, in waves of 2 to 3

Before the first wave, run the "Context first" row of step 3b so the dossiers
exist when the workers read `evidence/`.

Use the Agent tool, `subagent_type: general-purpose`, `model` pinned to the chosen
model (`opus` for `opus` and `hybrid`; `fable` for `fable`). Run 2 to 3 at a time,
not all at once. On a small or shared machine check memory before each wave
(Linux: `free -m`); if available memory is under about 3000 MB, drop to one at a
time.

Each worker gets the prompt below with its area filled in. Do not include this
thread's opinions; the worker reads cold.

```
You are auditing ONE area of a codebase for security and code health.

Checkout (read-only, do not edit/create/delete files in it, run no git command
that writes, run no application, use no network, touch no database):
  <WORKTREE PATH>   commit <SHA>
Your area: <FILES/DIRS>  (~<N> lines)
Write your full findings to: <OUT>/areas/<area>.md  (create only this file). If
you cannot write that file, return your FULL findings in your reply instead and
say the write failed.
Reply with at most 25 lines: counts by severity, your top 5, and anything you
could not review.

Mechanical evidence already gathered (use it, verify it, extend it):
  <OUT>/evidence/duplicates.md   (read the clusters that touch your area)
  <OUT>/evidence/hotspots.md
  <OUT>/evidence/churn.txt
  <OUT>/evidence/pattern-census-counts.md  (text-pattern counts of "same job,
      many ways"; leads only, open the examples)

Read the riskiest files in your area FULLY (auth, routers/endpoints, anything
that runs a subprocess or shell, reads/writes files, builds SQL, calls external
services, handles secrets). For the rest, read what the hotspots and duplicate
clusters point at, then sample. Say plainly what you read fully vs skimmed.

Look for:
SECURITY: injection (SQL/shell/template), auth/authz gaps and missing tenant or
RLS scoping, secrets handling, SSRF and unvalidated outbound URLs, unsafe
deserialization, path traversal, insecure defaults, fail-open error paths,
unvalidated input at real boundaries.
CODE HEALTH: functions that duplicate or nearly duplicate another (inside or
ACROSS areas; use the clusters), re-invented helpers, dead code and unused
exports, premature abstraction, over-long or high-complexity functions,
inconsistent error handling, swallowed exceptions, naming that does not match
behaviour, comments that say WHAT not WHY, stale TODOs, doc-vs-code drift,
critical paths with no test.
SAME JOB, MANY WAYS: for each recurring job in your area (a control such as a
button, pop-up, field or table; a loading, error or empty state; formatting a
number or date; a list of allowed values; a guard; a database call; a settings
read; a script's argument and dry-run handling), say how many different ways it
is done, with one file:line per way and a rough site count, and name the shared
version if one exists and how many sites bypass it. This is NOT the same as
duplicated functions: the copy may be inline markup, a class string or five
repeated lines. Report it as Category: pattern. If the project has a standards
map (docs/architecture/standards/), say whether the job is already decided
there. Do not judge deliberate copies as defects: flag them as a question.
Also read the scanner output in <OUT>/evidence/ that touches your area, and any
dossier in <OUT>/evidence/context/. Do NOT run security plugins yourself: the
main thread runs any that are installed, so memory and agent counts stay bounded.

Every finding, in this exact shape:
  ID: <AREA>-<NNN>
  Severity: Critical | High | Medium | Low
  Category: security | duplication | pattern | complexity | dead-code |
            error-handling | test-gap | drift | other
  Where: file:line (and every other location, for duplicates)
  What: one sentence
  Scenario: the CONCRETE failure (inputs/state -> wrong outcome). For health
            findings: what it costs a maintainer. "Bad practice" is not enough.
  Fix: the recommended change, and the smallest safe first step
  Effort: S (<1h) | M (half a day) | L (more)
  Change-risk: Low | Medium | High (how likely a fix breaks something)
  Tests-needed-first: what coverage must exist before touching it
  Confidence: High | Medium | Low, and why
Say explicitly if a category had no findings. Do not pad. Never print the value
of a secret or the contents of any .env file: report location only.
```

Skip any area whose `areas/<area>.md` already exists (`-resume`).

### 3b. Optional plugin passes (main thread, one at a time)

These passes are OPTIONAL. They use Claude Code plugins from the
`trailofbits/skills` marketplace; the audit is complete without them. Run only
the ones that are installed, from THIS thread, not inside workers (a worker may
not be able to start its own agents). Several start agents of their own, so run
them one after another, never alongside a worker wave. Every output goes under
`$OUT/evidence/`, never into the worktree. If a plugin is not in the skill list,
record "not run: not installed" and carry on.

| Pass | Skill | Run on | Output |
|---|---|---|---|
| Context first (before step 3 workers, for the 2 to 3 riskiest areas: auth, tenant or row-level scoping, anything that starts processes) | `audit-context-building:audit-context` | those areas only | `evidence/context/` dossiers the workers read |
| Insecure defaults | `/insecure-defaults:audit` | whole tree, or the config, env and auth areas | `evidence/insecure-defaults.md` |
| Misuse-prone design | `sharp-edges` | API, config schema and tenant-scoping code | `evidence/sharp-edges.md` |
| Spec drift (`-spec` only) | `spec-to-code-compliance:spec-compliance` | the named spec files against the code (one run per spec; confirm the list with the user at the checkpoint) | `evidence/spec-compliance.md` |

Results are leads for step 4. Say in the report which passes ran.

### 4. Verify before you believe

Read all area reports and the 3b evidence. For every Critical and High finding
(cap at about 20, take the Criticals first), try to disprove it yourself by
reading the code, in six steps:

1. Restate the claim in one sentence: who the attacker is, what they send and
   what they gain. If you cannot say it plainly, it is not a finding.
2. Trace the value from where the attacker supplies it to the line in question,
   citing file:line at every hop. An earlier check may make the bad case
   unreachable.
3. Attacker control: can that login really set the value, or is it set by the
   server, a constant, or already validated?
4. Protections: does something prevent it entirely (framework behaviour, a
   database constraint or policy, a parametrised query), or only make it harder?
5. Real impact: what could they read, change or break that they could not
   already?
6. Argue the other side once: the strongest reason this is NOT a bug.

**Use no verification skill for this and build no proof of concept**: this audit
is report-only and must not build or run exploits, and a named verification
skill can bring a completion hook that then blocks every reply in this thread.
Record `confirmed`, `could not reproduce`, or `partly true` with the reason in
`$OUT/verification.md`. Findings that fail go in a "Rejected on verification"
list in the report, not silently dropped. Spot-check three or four duplicate
clusters by diffing the actual functions.

**Variants (optional).** If the `variant-analysis` plugin is installed, for each
CONFIRMED Critical or High security finding (cap at 5), run
`variant-analysis:variants` with the finding as `bug`, `root` set to the worktree
and `out` under `$OUT/evidence/`. Add any new instances to the findings with
their own IDs, marked "found by variant analysis".

### 5. Synthesis: the assessment and the plan

Dispatch ONE agent (the synthesis model: Opus for `opus`; Fable for `hybrid` and
`fable`), told to read
every area report, `verification.md`, and the evidence files, and to write two
files. Brief it on the contents below exactly.

**`$OUT/ASSESSMENT.md`**
1. Scope, commit SHA, models, what was and was NOT reviewed (be honest about
   skimmed areas and skipped checks).
2. Executive summary: overall health in plain English, top 5 risks, what is good.
3. Per-area table: a qualitative rating (A to E) with a one-line reason each. No
   invented numeric scores.
4. Cross-cutting themes (e.g. "five handlers each carry their own copy of the same
   retry logic"), with counts and locations.
5. Security findings, ranked, verified status shown.
6. Duplication and consolidation opportunities, ranked by lines removable and by
   how risky the consolidation is.
6b. Same job, many ways: one row per recurring job, built from the workers'
   `pattern` findings and the pattern census, across areas (a job that looks
   small in every single area can be large in total). Columns: the job; how
   many ways and how many sites; the shared version if one exists and how many
   sites bypass it; a candidate standard; whether the standards map already
   decides it (if the project has one); payoff and migration cost. Rank by sites. Every row states
   whether its count was confirmed by opening examples or is a script count
   only. Deliberate copies go in "Questions for the owner", not here.
7. Complexity and dead-code hotspots weighted by churn.
8. Test-coverage gaps that block safe refactoring.
9. Rejected-on-verification list and known limits.

**`$OUT/REMEDIATION-PLAN.md`**
- Ordered batches, each a set of PRs small enough to review:
  0. Safety nets: tests that must exist before refactoring (name them).
  1. Critical/High security fixes.
  2. Dead-code deletion (lowest risk, biggest tidy-up per hour).
  3. Duplicate consolidation (shared module + migrate callers one at a time).
     For a "same job, many ways" row the shape is: decide the standard (the
     owner's explicit yes, written down where the project keeps such
     decisions), build or choose the shared piece, migrate in batches
     (codemod where the copies are identical; skip and report odd cases, never
     force them), then a shrink-only lint or CI ratchet so it cannot regrow.
  4. Complexity refactors, hottest files first.
  5. Low-severity polish, only if cheap.
- For each batch: finding IDs, goal, files, effort (S/M/L), change-risk, what
  must be true before starting, how to verify (specific tests/commands), how to
  roll back, which batches can run in parallel, and a **suggested model** per task
  (a cheaper model for well-specified moves, a strong one for refactors needing
  judgement, the strongest only for large coupled redesigns).
- For every security fix PR and every consolidation PR, the verify step includes
  a security-focused review of the PR's diff before merge (the
  `differential-review` plugin if installed, or any diff review).
- A "Quick wins" list: the 10 best value-for-effort items.
- A "Not worth doing" list with reasons, so effort is not spent on churn.
- The project conventions each PR must follow, taken from the project's own
  written rules (CLAUDE.md, CONTRIBUTING and the like): changelog, tests, where
  docs go. Quote them, do not invent them.
- "Questions for the owner": decisions only they can make (e.g. is this
  duplication intentional because the modules must stay independent?).

After it returns, read both files. Check that every finding ID the plan cites
exists in an area report, that batch ordering respects the safety-net-first rule,
and that nothing in it contradicts `verification.md`. Fix or flag inconsistencies.

### 6. Hand over

Write `$OUT/README.md` indexing the files. Reply with: the commit audited, models
used and roughly what ran, the executive summary, the top 5 risks, the top quick
wins, and the path to the folder. Offer (do not do unasked) to put a copy of
ASSESSMENT.md and REMEDIATION-PLAN.md in the repository, where the project keeps
such documents, on a branch. Never copy the `evidence/` folder into a
repository: scanner output can contain secrets.

Clean up: `git -C <REPO> worktree remove --force <WORKTREE>`, then confirm the
user's own checkout is unchanged: `git -C <REPO> status --porcelain` gives the
same output as the one you kept in step 0.

## Guardrails

- **Report-only.** Never edit the audited code, never open a fix PR, never merge.
  Turning the plan into changes is a separate, explicit step the user chooses.
- Never print or log secret values or `.env` contents. A tracked secret is
  reported by location only.
- State confidence honestly. Two passes agreeing, or a tool flagging something,
  raises confidence; it does not prove the finding.
- A static index finds copies by shape, not intent. Some duplication is
  deliberate (modules that must stay independent): flag it as a question, do not
  assume it is a defect.
- If a worker fails or returns something unusable, say so in the report and do
  not present a partial audit as a complete one.
