---
name: smoke-gate
description: Use when the user types /smoke-gate, or asks "does this need a smoke test", "should we browser-test this before shipping", or wants UI work checked in a real browser before it is called done. Decides whether the work in this thread actually warrants a browser smoke test (front-end files touched, or a new or changed user-facing route or flow), shows its reasoning and a recommended verdict, and only on the user's go-ahead runs a short smoke on desktop and a phone-width screen. Never starts a browser unprompted. Args: force, pr <N>.
---

# /smoke-gate: decide whether to smoke-test, then maybe do it

A thin decide-then-act unit. Its job is to answer "is there a reason to run a browser smoke test on this work?", and only when the answer is yes and the user confirms, to run one. It exists so UI work gets verified without starting a browser for changes that do not need it (backend-only, docs-only, config-only).

Do not run it on a thread with no code changes at all. Say there is nothing to decide and stop.

## The verdict is always the user's

This skill never starts a browser on its own. It works out a recommended verdict, shows the reasoning in one line, and waits for an explicit go or no. A bare `/smoke-gate` is permission to detect and recommend, not to run.

## 1. Scope detection (read-only)

Shell variables do not survive between separate Bash calls, so run this as one call:

```bash
BASE=$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null || echo origin/main)
git branch --show-current
git status --porcelain
git diff --stat "$BASE"...HEAD
git diff --stat            # uncommitted work counts too
gh pr view --json number,title,state,mergedAt 2>/dev/null   # only if the gh CLI is installed and a PR exists
```

If the `git diff` line fails with "ambiguous argument" or "unknown revision", the default branch was not found. An error is not an empty diff: find the default branch (`git remote show origin`) and run the diff again against it.

If the diff is empty because the work is already merged, read the merged pull request (`gh pr diff <N> --name-only`) or the merge commit instead. An empty diff on an up-to-date default branch does not mean there was no work.

With `pr <N>`, read that pull request's diff instead (`gh pr diff <N> --name-only`).

Also use the thread itself: you already know which screens this conversation touched. Do not re-derive what the conversation already established.

## 2. Warrant verdict

Recommend **SMOKE** if either is true:

- The diff touches front-end files: component, page, template or style files (for example `*.tsx`, `*.jsx`, `*.vue`, `*.svelte`, `*.html`, `*.css`, `*.scss`, server-rendered templates).
- The work adds or changes a user-facing route, page, pop-up, wizard step, or a start-then-wait flow (press a button, a job runs, the screen polls for the result), even when the diff looks small. These are the kinds of change that break without any test noticing.

Recommend **SKIP** when the change is:

- backend-only, with no front-end files and no screen discussed in the thread
- docs or changelog only
- config or infrastructure only
- test-only
- a refactor that moves code without changing any route, flow or appearance

If the signals disagree (a `.tsx` file was touched, but only a comment or a type), trust what the change means over the file extension, and say so: "`Foo.tsx` touched but it is a type-only edit, recommend SKIP."

With `force`, skip this step and recommend SMOKE. It still asks before running.

## 3. Where can the work be seen?

A smoke test needs a running copy of the app that contains the change.

- **Merged and deployed.** The change is on the default branch and the project has a deployed site. Find the site address in the project's instruction file (`CLAUDE.md`, `AGENTS.md`), README or deploy config. If you cannot find it, ask. Never guess an address. Then confirm the deploy has finished (the deploy status, a version marker, or the change visible on the page). Right after a merge the site may still serve the old build. If you cannot confirm it, treat the work as not deployed.
- **Not merged, or not deployed yet.** The deployed site cannot show this work. The options are a local run (start the project's dev server the way its README says) or waiting until it ships. Do not start a local server without asking. Offer both:
  > This is not deployed yet, so the live site cannot show it. I can start the app locally and smoke that now, or we defer to a smoke on the live site after it ships. Which?
- **A preview deployment** for the branch, if the project has one, is the best of both. Use it when the pull request or the thread names its address.
- **With `pr <N>`**, a local run must be started from a checkout of that pull request's head, in a separate git worktree. The current checkout may not contain that code, and a smoke of the wrong code proves nothing. Never switch the user's branch to get there. If a separate checkout is not possible, use the preview or defer.

## 4. Say it in one line and ask

Examples:

> Diff touches `SettingsPage.tsx` and adds a `/billing` route: **recommend SMOKE** (front-end files, new route). Not deployed yet. Local, defer or skip?

> Diff is `worker/extract.py` and one doc: **recommend SKIP** (backend and docs, no screen involved). Smoke anyway? (yes / no)

A one-word answer is enough.

## 5. Run or skip

**Skip, defer or no:** run nothing. Record one line: `smoke skipped: <reason>`.

**Go:** first look for the project's own way of doing this, and prefer it:

- a project smoke skill or command (look in `.claude/skills/` and `.claude/commands/` for names containing `smoke` or `e2e`)
- a script (`package.json` scripts, a `Makefile` target, a `playwright.config.*`, a `cypress.config.*`)

If there is one, name it and say you will use it. Before running it, find out and state which address it targets and whether it writes (submits forms, creates records, sends anything). The live-site rule in step 5b applies to a project script too: if it would write to a deployed site with real data, do not run it without the user's yes to exactly that.

If there is none, run the built-in smoke below with whatever browser tool this session has (for example the Playwright tools). If the session has no browser tool, say so and hand the user the flow list from step 5a as a manual checklist instead. Do not pretend to have looked.

### 5a. Agree the flows first

List 3 to 6 short flows that exercise what changed, one line each ("open Settings, change the display name, save, reload, name is still there"). Mark any step that writes, sends, pays or deletes. Show the list and wait for the user's yes or edits.

### 5b. Rules for the run

- **Read-only on a live site unless told otherwise.** On a deployed site with real data, do not submit forms, send messages, pay, or delete anything unless the user said yes to that specific step. On a local or preview copy with throwaway data, writes in the agreed flows are fine. Check that it really is throwaway before the first write: confirm which database, payment service and email service the copy is connected to (read setting names and hosts, never print secret values). A local app often points at a shared database, a live payment key or real email. If you cannot tell, treat it as live.
- **Logins.** Never ask the user to paste a password into the chat, and never print one. Use a test account the project documents (read its details from where the project keeps them, without echoing them), or ask the user to log in inside the browser window and tell you when they are in.
- **Two screen sizes.** Run each flow at a desktop width (about 1280 px) and again at a phone width (375 px). On the phone width, also check nothing is cut off, nothing scrolls sideways, and buttons are large enough to tap.
- **Look under the surface.** After each flow, read the browser console and the network requests. A red console error or a failed request (4xx or 5xx that the flow did not expect) is a finding even when the screen looks right.
- **Evidence.** Take a screenshot at each failure. Save screenshots outside the repository (a temp or scratch folder) when the browser tool allows it. Some tools refuse paths outside their own folders: then leave the filename out so the tool uses its own output folder, and delete the files you made at teardown. Never leave screenshots in the working tree.
- **Do not fix anything.** This skill reports. Fixes are a separate step the user asks for.

### 5c. Local run and teardown

When the target is a local run, start the app the way the project's README or instruction file says, and note the process id of everything you start. If starting it needs secrets or services you do not have, stop and say what is missing. Do not improvise credentials.

When the smoke is finished, or fails part-way, always tear down:

1. Stop only the processes you started, by process id.
2. Remove any temporary files and any throwaway database you created.
3. Restore any config file you changed to run locally. Prefer environment variables or command-line flags over editing a config file at all. If you must edit one, copy it to a folder outside the repository first and restore from that copy. Never restore with `git checkout` or `git restore`: the file may hold the user's own uncommitted edits, and those commands would wipe them.
4. Delete screenshots and other files the browser tool wrote inside the repository.
5. Run `git status --porcelain` and compare it with the output from step 1. It must match. For any file that was already modified before the smoke, compare `git diff` on it too, because the status line looks the same whether or not a smoke edit was left behind. If anything differs, say exactly what.

## 6. Return the findings

Print this, or hand it back to the skill that called this one:

```
SMOKE-GATE: <SMOKED live | SMOKED preview | SMOKED local | SKIPPED (reason)>
Flows: <n> run, desktop and 375 px
<one row per flow: name, desktop PASS/WARN/FAIL, phone PASS/WARN/FAIL>
Findings:
  - <FAIL or WARN: screen, what was done, what happened, what was expected>
(or "no findings")
Not checked: <anything in the agreed list that was not run, and why>
```

PASS means the flow did what was expected with a clean console. WARN means it worked but something is off (a console error, a slow or failed background request, a layout problem). FAIL means the flow could not be completed or showed the wrong result.

## Args

| Arg | Behaviour |
|---|---|
| (none) | Full gate: detect, verdict, ask, run or skip, return findings. |
| `force` | Skip the verdict and recommend SMOKE. Still asks before running. |
| `pr <N>` | Read pull request N's diff instead of the current branch's. |

## What this skill is not

- **Not an automatic test.** It always asks before a browser starts.
- **Not a replacement for a test suite.** It is a short human-style look at what changed, and it says what it did not check.
- **Not a fixer.** It ends at the findings.

## Mistakes to avoid

| Mistake | Instead |
|---|---|
| Starting the browser because the diff "obviously" needs it | Recommend, then wait for the go |
| Smoking the live site for work that is not deployed | Step 3: local, preview or defer |
| Guessing the site address | Read it from the project, or ask |
| Reporting PASS from the screen alone | Check the console and the network requests too |
| Leaving a dev server running | Step 5c teardown, every time |
