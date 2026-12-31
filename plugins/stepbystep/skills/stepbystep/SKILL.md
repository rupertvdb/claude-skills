---
name: stepbystep
description: Use when the user types /stepbystep, or asks "what do I do next", "give me the steps", or "break it down into steps I can follow" about a staged build, deploy, install or migration in the thread, and needs the next set of things THEY must do, in plain terms they can follow one at a time. Not for explaining what already happened, and not for planning a day.
---

# /stepbystep: the next stage, as steps the user can just follow

Read the thread, work out what **the user** has to do next, and hand it over as a short numbered list of small, plain-language steps. An explanation says what happened. This says what to do now.

If extra text follows (`/stepbystep the server install`), cover only that part. With no argument, cover whatever the thread says is next.

## What to cover

- Only the **next stage**, not the whole plan. If the thread has a long runbook (phases, waves, numbered sections), show the next chunk, usually 3 to 8 steps, then name what comes after in one line.
- Only things **the user** does. Before writing the steps you may run read-only checks yourself (read files, `git status`, `--help`) so the steps use real names, paths and numbers. Edits and anything that changes state become steps for them, or a question to them, not something you do first.
- If the next item is a **decision** (pick A or B), state it as one plain sentence with the options and stop. Do not turn an undecided choice into steps.
- If there are several possible next actions, say which one you picked and why in one line, or list them in a line each and ask which.
- If the thread has no clear next action, say so in one line and ask what they want to do.
- **Never guess a value the steps depend on.** A folder, path, host, service name, database name, user account or address goes into a step only if the thread states it, a file you read states it, or a read-only check you ran confirmed it. If one is missing, ask for it in one line before writing the steps (several missing values go in the same message), or stop the list at the last step that does not need it. Do not write a likely value, and do not write a step that tries two or three candidates in turn. A check you ran on your own machine says nothing about a different machine the user will run the steps on.

## Output shape

1. **Where we are.** One or two plain sentences: what is done, and what this stage achieves. A short everyday analogy only if it helps.
2. **The steps.** A numbered list. Each step has:
   - **One action** in plain words, with the place named: which machine, which terminal window or user account, which website or dashboard, their phone. People run several windows at once, so "in the terminal" is not enough when there is more than one. Use the names the thread has been using.
   - **The exact thing to paste or click**, in a code block, ready to run, with full paths. A code block must work when pasted into the place you named: a database query goes inside the full command that runs it, never as bare SQL for a shell. Use the commands and connection details the thread has already established. If it is unclear which database, server or environment is meant, ask.
   - **What you should see.** One short "expect" line describing the output, page or number. If you could not check the command from where you are, say "not checked from here".
3. **If it is different.** Say once, after the list: "stop and paste what you see back to me". Add a hint under a single step only where a specific failure is known.
4. **After this.** One line on what the following stage is.

**The way back.** For schema changes, deploys, deletes and anything that restarts a service or logs people out, put the safety step **before** the risky one: a backup or an is-anyone-using-it check as its own numbered step, or a one-line undo.

## Style rules

- Plain words first. Define each technical term the first time it appears ("the reverse proxy, the program that receives web requests first").
- One action per step. If a step contains "and then", split it.
- Say **why** in a few words when a step looks pointless or skipping it would be risky ("this saves a copy first so we can undo").
- No preamble, and do not re-explain the design. They have seen it.
- **No placeholders in anything they could paste.** This covers code blocks and commands inside a sentence, and every form: `<id>`, `<the folder from step 1>`, `YOUR_PATH`, `PUT_X_HERE`, `/path/to/app`, `...`. People paste blocks as they are, and a shell reads `<id>` as a file redirect. If a command needs a value nobody has yet, do one of two things: capture it into a shell variable inside the same block, or stop the list at the step that finds it, describe the next step in words with no command, and say "paste me the output and I will write the rest". An optional or "if you are not sure" command follows the same rule.
- **Last check before sending:** reread every command in the reply, inline ones included. If one needs editing before it would run, take it out.
- Write for a smart generalist who is hazy on this technical layer, not for a child.

## Before handing the steps over

- Check that each command and flag exists (`--help`, or another read-only check) where you can from your own shell. For steps on a machine, account or website you cannot reach, say you could not check them.
- If a step's output could contain secrets (environment dumps, config or `.env` checks), warn them and write the command so it filters the values out. Do not ask them to paste back lines containing KEY, TOKEN, SECRET or PASSWORD. Never put a secret value in a step.
- Respect who can do what. If the project's instruction file says a kind of action belongs to a particular account or person (an admin shell, a production database, a merge), address the step to that account, and do not suggest a way around it.
- Do not run the steps yourself. This skill produces instructions.

## End

Finish with one line: "Tell me what you see after step N, or say 'next' for the following stage."

## Mistakes to avoid

| Mistake | Instead |
|---|---|
| The whole runbook at once | The next 3 to 8 steps, then one line on what follows |
| "Run the migration" with no command | The exact command, in a block, for the named window |
| A command you never checked exists | Check it, or say "not checked from here" |
| A plausible folder or host filled in, or a step that tries two likely folders in turn | Ask where it is, then write the step |
| Bare SQL handed to someone at a shell prompt | Wrap it in the command that runs it |
| The backup mentioned after the risky step | The backup is its own step, before |
| Doing the steps for them | Instructions only, unless they then ask you to |
