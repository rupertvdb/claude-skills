---
name: newthread
description: Use when the user types /newthread, or asks to "start a new thread", "hand this off to a fresh session" or "wrap this thread up and give me a prompt to continue". If only worded as the thread being long or token-heavy, ask one line first instead of writing anything. Writes a short handoff file checked against git and hands back a paste-ready prompt for the next session. Args: an optional short topic slug, a folder to save in, -inline for a small thread that needs no file.
---

# /newthread: save this thread's state, hand back a prompt for the next one

State moves through a verified file, not through the conversation. The new thread starts with an empty context, reads one short file, checks it against git, and carries on. Cheap for the user (one paste), cheap for the new thread (it reads about a page, not the history).

You are the thread being retired. You have the context; do the work yourself, no subagents.

## 1. Check ground truth (one shell call, not memory)

Runs in every mode, `-inline` included. Only for the repos and worktrees this thread actually touched. Pass `-C <path>` to git so it works wherever the session started:

```bash
date -u +%Y-%m-%d-%H%M
git -C <repo-or-worktree> fetch -q origin
git -C <repo-or-worktree> status -sb
git -C <repo-or-worktree> log --oneline <default-branch-ref>..HEAD   # commits not on the default branch
git -C <repo> worktree list
```

`<default-branch-ref>` is usually `origin/main`; check with `git -C <repo> symbolic-ref --short refs/remotes/origin/HEAD` if unsure. A branch with no upstream shows no "ahead N" in `status`, which is why the `log` line is there.

If the project uses pull requests and a CLI for them is available (for example `gh pr list --state all --head <branch-this-thread-created>`), look up only the branches this thread created: a list of all your open pull requests cannot tell threads apart.

Also list anything this thread left running: background agents it dispatched, terminal multiplexer sessions, long-running commands, dev servers.

If a claim in your head disagrees with git, git wins; write what git says. Commits that exist only locally (no upstream, or ahead of the remote) go in section 3 of the handoff as **NOT PUSHED**, with the branch and the worktree path.

## 2. Write the handoff file

Where, first match wins:

1. a folder the user named;
2. a folder the project's own instructions name for handoffs or session notes;
3. `~/handoffs/` (create it if needed).

Never write it inside a git working tree unless the user asked for that: it is session state, not project content, and it would show up as a stray file for everyone else. Never write it to a world-readable temp folder.

File name: `<slug>-<YYYY-MM-DD-HHMM>.md`. Slug: the argument if given, else 2-4 words from the thread's topic.

Fill exactly these sections, in this order. Cap: about 70 lines. Forward-looking: the new thread does not need the journey.

```
# Handoff: <topic>, <date time UTC>
Snapshot. Verify against git before relying on any line.

## 1. Goal and where we are
2-4 lines.

## 2. Done and verified
PR/commit/branch/migration, each with the command that proves it.

## 3. In flight
Uncommitted files (path), unmerged PRs, running agents or sessions, worktrees to clean up, steps waiting on a person.

## 4. Decisions made (do not reopen)
Each with the one-line reason, plus options already rejected.

## 5. Next steps, priority order
Step 1 is a concrete first action (file, command or question), not "continue".

## 6. Read first / already digested
Files:lines the new thread must read, and files it should NOT re-read because sections 1-5 already carry their conclusion.

## 7. Gotchas and unverified claims
Things that look wrong but are not; anything stated from memory rather than checked (label it UNVERIFIED).
```

Content rules:

- Never put secrets, `.env` values, API keys, real customer documents, or personal details (phone, email, bank) in the file. Describe, don't paste.
- Paths are absolute. Commands are paste-ready, with an `expect:` line where the output matters.
- If the thread is mid-way through something that must not be left half-done (a database change, a running deploy), put it at the top of section 3 in bold.

## 3. Memory: at most one write

Only if the assistant has a persistent memory or notes folder for this project. If the thread produced a durable fact or preference that a future thread would otherwise lose, update the matching existing note. Do not create a duplicate. Do not copy handoff content into memory.

A pointer to the handoff file belongs in memory only for an ongoing multi-thread project, and it REPLACES that project's previous pointer; never add a second one. For a one-off thread, skip it: the prompt you hand the user is the pointer.

## 4. What this skill does NOT do

- Does not commit, push or merge.
- Does not close or stop anything. Running agents or sessions stay up and are listed in section 3.
- Does not run any other close-out step (lesson capture, release, cleanup). If the thread shipped meaningful work and something like that is still owed, say so in one line.

## 5. Reply to the user

In this order, nothing more:

1. The handoff file's path (as a clickable link if the editor supports it), with its line count.
2. The paste-ready prompt in one fenced block (template below), with `<...>` filled in.
3. One line each for: anything left running, anything left uncommitted or **NOT PUSHED**, anything you deliberately did not do.
4. When it is safe to close this thread. If agents dispatched from it are still running, say "don't close this thread until they report: their reports land here, not in the new thread". Otherwise say it is safe to close once the new thread has read the handoff.

Prompt template (keep it under 12 lines; the detail lives in the file). `<handoff path>` is the full absolute path you wrote; `<worktree path>` is the absolute path of each repo or worktree the work is in:

```
Continuing from a previous thread. Read <handoff path> first; it is a snapshot, not gospel.
1. Check its "In flight" section against git (git -C <worktree path> fetch, status -sb, log <default-branch-ref>..HEAD, and the pull request list if there is one) and check for another session already driving this work before writing anything. The thread that wrote the handoff is the expected predecessor and should be closed or idle; any OTHER busy session on the same work means stop and ask me.
2. Do not re-read the files its section 6 marks "already digested", and do not reopen section 4.
3. Tell me in 3-5 lines what you believe the state is and the first step you will take. If that step builds, dispatches agents, or is irreversible or shared (merge, push, deploy, database change, delete, restart), restate it in one sentence and wait for my yes; otherwise go ahead.
Task: <one sentence: the first next step>.
```

## `-inline` (small threads)

No file, no memory write; section 1 still runs. Reply with the prompt only, with the section 1-5 content folded into it as a compact block (about 25 lines). Use it when the thread's state fits comfortably in a paste; otherwise write the file.

## Mistakes to avoid

| Mistake | Instead |
|---|---|
| Writing the whole story of the thread | State, decisions, next steps only |
| "Next: continue the build" | Name the file, command or question |
| Trusting your recollection of PR or branch state | Section 1 commands first |
| Pasting file contents into the handoff | Path and line numbers; the new thread reads them if needed |
| Handing over without listing running agents | Section 3 names them, or says "none" |
| Saving the handoff inside the repository | A folder outside it, unless the user asked |
