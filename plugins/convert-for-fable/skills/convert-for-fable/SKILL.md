---
name: convert-for-fable
description: Use when the user types /convert-for-fable, or asks whether a plan, design or spec should be built by Fable (the top-tier Claude model), or wants it handed off to Fable. Checks the spec is ready and worth the top tier, picks the build route, and produces a self-contained handoff brief. Pass the spec path as the argument.
---

# /convert-for-fable: should the top-tier model build this, and how?

Take a design or spec document (path as the argument, else the spec in this thread) and decide whether and how Fable builds it. Fable is the most capable and most expensive tier (Fable, then Opus, then Sonnet, then Haiku). Spend it where judgement and risk are highest, not on mechanical work.

If your account's top tier has a different name, read "Fable" below as "your top-tier model".

## 1. Gate: run it against the spec as it exists now

Read the whole spec first. If the spec exists only in this thread, offer to save it to a file first, then gate the file: a builder cannot read a conversation. Then:

**Pass** when all of these hold:

- The design is written down, in a file the builder can read.
- The decisions that shape the build are made. Open questions are listed, not hidden.
- It is a first-shot build of a well-specified system, and it is large or risky enough that top-tier judgement pays for itself (many moving parts, money or data loss at stake, security boundaries, a migration that is hard to undo).

**Fail** when any of these hold:

- It is still a vague idea. Brainstorm and write the spec first.
- The spec has an unresolved decision that the rest depends on.
- The work is mechanical and well specified (renames, boilerplate, a small bug fix, following an existing pattern). Use a cheaper tier.

Give the verdict in two or three lines with the reason. On a fail, say what would flip it (usually: finish the spec, settle the named decisions) and stop.

A "no" is not permanent. If the user comes back after the spec is finished, run the gate again on the finished spec. Do not hold them to the earlier answer.

## 2. Route: only if it passes

Recommend one, with the literal steps.

Check the exact model name your install offers (`/model` lists them) before naming it in any step. A short alias can point at an older version than the newest one.

Routes 2 to 4 need the spec committed where the builder can read it. If it is not committed, say so and ask. Do not commit it yourself without a yes, and never onto the default branch unasked.

1. **Switch this thread to Fable.** The default when the user wants to watch. Type `/model`, pick Fable, raise the effort level for a long build if you want, then say "go". It keeps the full context, runs in front of you and can be interrupted.
2. **A fresh Fable thread.** Just as watchable, but it starts cold, so the spec must be committed where the new thread can read it, and the brief from step 3 is what you paste in.
3. **A background Fable agent.** Only when the user explicitly wants it detached or unsupervised. Use a subagent with the model set to Fable, or a headless run. For a headless run, save the brief to a file outside the repository and feed it in from the file (`claude -p --model` followed by the model id, with the brief file redirected to standard input). Never paste the brief between double quotes on a command line: the shell would run any command quoted inside it, including the ones the brief forbids. A headless run cannot answer permission prompts, so it also needs an explicit, narrow set of allowed tools or a permission mode that the user has approved for this build (see `claude --help`). Without one it builds nothing; do not reach for a mode that skips all permission checks. Give the agent its own git worktree. On a small machine, start heavy agents one or two at a time, never all at once.
4. **Split by phase.** When the phases are independent and mostly mechanical: a cheaper model builds the mechanical phases, and Fable takes only the hard ones and the final review.

Say which you recommend and why in one line.

## 3. Handoff brief

Write a self-contained brief for whoever builds, so a cold start can succeed. It contains:

- **The goal**, the spec path (committed, readable from the builder's working copy), and the phases with the check that ends each one.
- **Decisions already made**, each with its one-line reason, so the builder does not reopen them.
- **Open questions, framed as advisory.** Tell the builder to settle these itself and note what it chose, not hand them back.
- **Where the work happens.** An isolated branch or worktree off the default branch, never a checkout someone else is working in.
- **What "done" means.** Copy the project's existing definition (tests that must pass, the changelog or docs it expects, how the pull request is opened) from the project's instruction file or an earlier brief. Do not write it from memory.
- **Hard rules, copied word for word.** Anything the project has a rule for (secrets, destructive git commands, deploys, production data) goes in as the exact list of do and do-not actions, not as a paraphrased outcome like "be careful with secrets".
- **Bindings carried exactly.** If the spec says "mirror X fully", the brief says that. No "or a simpler version at minimum" escape hatch.
- **Guards for cost and correctness.** Where the build touches money, paid usage, or deletes, name the guard as a requirement and name the test that proves it.
- **No auto-merge.** The builder opens a pull request and stops. The user reviews it.

Never put secrets, keys or real customer data in the brief. Describe where they live instead.

## Rules

- **Never start the same brief twice.** If the user says they will run the brief in another thread, hand it over and stop. Before starting any agent, ask whether this task is already running somewhere else.
- **Lead with the short ask.** Open with the verdict and "say go and I will run it" (or the two steps the user takes). The brief itself goes below, or in a file outside the repository unless the user names another place, not in the user's face.
- **Be honest about the limits.** A big first-shot build comes back needing review. Expect fine visual polish and reversals to happen afterwards in a normal interactive session.
- **This skill does not build.** It ends at the verdict, the route and the brief, unless the user then says go.
