---
name: second-opinion
description: Use when the user types /second-opinion, or asks for "a second opinion", "the two-model review", "full code-health and security review", or an independent enterprise-standard review of a branch, PR or path. Runs the SAME review twice in isolated subagents on two different strong models (Opus and Fable by default), then merges the two reports into one prioritised list marking what both models found independently. Report-only, never edits code. Args: a target (branch, PR number or path), two model names to override the pair, -fast for a single pass.
---

# /second-opinion: the same review, run independently on two models

Two independent reviewers read the same code cold, each in its own context, and
never see each other's findings. What BOTH flag independently is very likely
real. What only one flags deserves a second look, not automatic alarm and not
automatic dismissal. Same idea as asking two doctors instead of the same doctor
twice.

This is deliberately different from the other checkers:

| Skill | What it is |
|---|---|
| a hostile single reviewer (such as `/adversarial`) | one reviewer, aimed at what THIS thread just produced |
| `/code-review`, `/security-review` | single-pass built-in reviews |
| **`/second-opinion`** | **two models, same full review, merged. For a branch/PR/path, not just this thread's work** |

## Args

| Arg | Effect |
|---|---|
| a target | A branch name, a PR number (`123` or `#123`), or a path inside a git repo. If none is given, ask which. Never guess. |
| two model names | Override the pair, e.g. `opus sonnet`. Default: `opus` and `fable`. Use the two strongest models you have access to; two passes on the SAME model are not an independent cross-check, so refuse that and say why. Below, "model A" is the first of the pair and "model B" the second. |
| `-fast` | Model A only. Cheaper, loses the cross-check. Say so in the report header. |
| `security` / `health` | Run only that half of the review (default: both). |

## Cost, said up front

This is a two-reviewer job and the stronger model is the expensive one. Before
dispatching, tell the user in one line what will run and why (e.g. "Opus + Fable
on PR 123: the second model is the independent cross-check"). Use each model at
its default effort, not max, unless the user asks. If the diff is tiny (a few
lines, docs only), say a single `-fast` pass is probably enough and ask.

## Procedure

### 1. Resolve the target into a stable, isolated copy

Never review the checkout you are working in: it can be dirty, mid-edit, and
behind the remote, so findings go stale or describe code that is not the real
code. `<REPO>` is the git root of the target.

First note what the user's own checkout looks like, to compare at the end:
`git -C <REPO> status --porcelain` (keep the output).

Work out `<ref>`, the exact commit to review:

- **PR number** (GitHub): `git -C <REPO> fetch origin pull/<N>/head:refs/remotes/origin/pr-<N>`,
  then `<ref>` = `origin/pr-<N>`. Other hosts: ask the user for the branch.
- **Branch**: if the repo has a remote, `git -C <REPO> fetch -q origin` first.
  Compare the local branch with `origin/<branch>`. If the local branch is ahead,
  or the branch was never pushed, or there is no remote, `<ref>` = the LOCAL
  branch, and say so. Otherwise `<ref>` = `origin/<branch>`.
- **Path**: `<ref>` = the default branch's tip (usually `origin/main`; `HEAD` if
  there is no remote). Say which you used.

Uncommitted changes in the user's checkout are NOT reviewed: only commits are.
If the target has uncommitted work, tell the user before dispatching.

```bash
git -C <REPO> worktree add --detach ~/.worktrees/so-<target-slug>-<HHMM> <ref>
```

**Shell variables do not survive between separate shell calls.** Work out the
real values once (the worktree path, the output folder, the commit), write them
down in your reply, and type the literal values into every later command. Never
run a later command with an empty variable in a path.

The worktree is the ONLY thing the reviewers read. Record the exact commit SHA
and the base it diffs against; both go in the report header. Tell the reviewers
the worktree path and base ref. For a PR or branch, the review scope is the diff
against the default branch (usually `origin/main`) PLUS the surrounding code it
touches. For a bare path, the
scope is that path.

### 2. Check the machine can carry two reviewers

On a small or shared machine (Linux: `free -m` and `uptime`), if available
memory is under about 3000 MB or the 1-minute load average is above about 3,
run the two passes SEQUENTIALLY (model A, then model B) instead of in parallel.
Independence is unaffected: each pass is still its own context.

### 3. Dispatch two isolated reviewers with the IDENTICAL prompt

Use the Agent tool, `subagent_type: general-purpose`, one call with
`model` set to model A and one with model B. When running in parallel, send
both in a single message. Before dispatching, look at the installed skills for
security or code-health review tools; if there are any, ask the user in one line
whether the reviewers may use them, and fill the OPTIONAL TOOLS line of the
prompt with the answer (or "none"). The reviewers read a folder outside the
project (`~/.worktrees/...`); if the session asks for permission to read it,
that is expected. Pass each reviewer exactly the prompt below (fill in
the worktree, ref and scope). Do NOT include any of this thread's reasoning or
conclusions: a reviewer that has been told what the author believes is no
longer independent. Do not show either reviewer the other's output.

```
You are an independent reviewer. Do a full enterprise-standard code-health and
security review of: <TARGET DESCRIPTION>.

Read ONLY from this isolated checkout: <WORKTREE PATH> (commit <SHA>; diff base
<BASE REF>). It is READ-ONLY for you: do not edit, create or delete files
inside it, and run no git commands that write (no add/commit/checkout/stash/
push). Do not run the application, call the network, or touch any database.

FALSE-POSITIVE CHECK. Before you report a Critical or High security finding, try
to disprove it yourself by reading the code. Use no skill or tool for this step,
and build or run no exploit or proof of concept. For each such finding:
  a. Restate the claim in one sentence: who the attacker is, what they send and
     what they gain. If you cannot say it plainly, it is not a finding.
  b. Trace the value from where the attacker supplies it to the line you are
     worried about, citing file:line at every hop. An earlier check may make
     the bad case unreachable.
  c. Attacker control: can that login really set the value, or is it set by the
     server, a constant, or already validated?
  d. Protections: does something prevent it entirely (framework behaviour, a
     database constraint or policy, a parametrised query), or only make it
     harder?
  e. Real impact: what could they read, change or break that they could not
     already?
  f. Argue the other side once: the strongest reason this is NOT a bug.
Keep it if it holds; keep it as "could not verify" and name the hop you could
not read; or drop it and list it under "Rejected on verification" with the
reason.

OPTIONAL TOOLS: <the caller lists here any security or code-health review skills
that are installed and that the user agreed to use, or writes "none">. Use
exactly those, one at a time, on the changed files only (never the whole
repository). If a named tool is unavailable, write "tool unavailable: <name>"
and carry on; never invent a tool result.

1. SECURITY: injection, auth/authz, secrets handling, SSRF, deserialization,
   insecure defaults, dependency/supply-chain risk. Apply the false-positive
   check above before you report a Critical or High security finding.
2. CODE HEALTH: dead code, premature abstraction, duplicated logic that should
   be one function, over-engineered scaffolding, inconsistent error handling,
   oversized functions/files, names that do not match behaviour, comments that
   explain WHAT instead of WHY, stale TODOs, and spec/doc-vs-code drift.
3. Return ONE prioritised report: Critical / High / Medium / Low. Each finding:
   file:line, the CONCRETE failure scenario (inputs/state -> wrong outcome, not
   "this is bad practice"), and a recommended fix. Report only; do not apply
   fixes. If you found nothing in a category, say so explicitly rather than
   padding.

Bar: the project's own written rules if it has any (CLAUDE.md, CONTRIBUTING,
architecture docs), and otherwise: no OWASP top-10 issues, no premature
abstraction, no dead code, secrets never printed or logged, validation only at
real boundaries. Never print the contents of any .env file or secret.
```

Add the `security` or `health` restriction to step 1/2 of the prompt if the user
passed it. For `-fast`, dispatch only the model A reviewer.

### 4. Verify before you report

Reviewers are confidently wrong sometimes. For EVERY Critical and High finding,
open the cited file:line in the worktree and check the claim yourself. Mark each
`confirmed`, `could not reproduce`, or `unverified (reason)`. Drop nothing
silently: a finding that does not hold up goes in a short "Rejected on
verification" list with the reason, so the user can see the reviewer was wrong
rather than wonder whether it was missed.

### 5. Merge into one report

Sections, in this order:

1. **Header**: target, commit SHA, base, models run (and effort), whether the two
   passes ran parallel or sequential, any pass that failed or was cut short.
2. **Found by BOTH (highest confidence)**: findings both models raised
   independently, ranked by severity.
3. **Model A only** / **Model B only** (use the model names): worth a second
   look, ranked.
4. **Where they disagree**: same code, different verdict (one says safe, one says
   exploitable). State both reasoning chains and which one your verification
   supports.
5. **Rejected on verification.**
6. **Agreement summary**: counts only (found by both / A only / B only).
   No invented precision, and no claim that two models agreeing proves
   something is right.

Every finding: severity, file:line, concrete failure scenario, recommended fix,
verification status. Report only; do not apply fixes and do not open PRs.

Write the full report to a folder the user named, else
`~/reviews/<target-slug>-second-opinion-<YYYY-MM-DD>.md` (create the folder if
needed). Never write it inside the repository unless the user asks; if they do,
put it where the project keeps such documents, on a branch. Reply with the
header, the "Found by BOTH" section, and the file path, not the whole document.

### 6. Clean up

```bash
git -C <REPO> worktree remove --force ~/.worktrees/so-<target-slug>-<HHMM>
```

Remove the temporary ref too if you created one. Confirm the user's own checkout
is unchanged: `git -C <REPO> status --porcelain` gives the same output as the
one you kept in step 1.

## Guardrails

- Report-only. Never edit the target, never merge, never push.
- Reviewers never see this thread's conclusions or each other's output.
- Do not claim certainty the evidence does not support: "both models flagged
  it" raises confidence, it does not prove the bug.
- If a reviewer pass fails or returns nothing usable, say so in the header and
  do not present a single-model result as a two-model one.
