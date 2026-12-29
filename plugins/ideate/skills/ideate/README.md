# /ideate

A Claude Code skill for tricky, open-ended problems where several different approaches are plausible and choosing the wrong one is costly. It runs a small team of agents to produce competing approaches, has them judged and attacked, and gives you one recommendation with its reasoning.

It gives a recommendation only. It never edits your code.

## Why it exists

Asking one model to "brainstorm" usually gets you several versions of the same idea, and the model then tends to defend whichever it wrote first. This skill fixes those two things:

- **Different starting points.** Each idea generator is given a different "lens" (for example: the smallest possible change, the most robust option, what others have already done, or removing the problem altogether). The ideas come out different because the briefs are different.
- **Outside criticism.** The ideas are scored by a separate judge against a rubric agreed before the run, and each surviving idea is attacked by a fresh reviewer that did not write it.

Most problems do not need this. So the skill starts with a fit check that can tell you not to use it.

## What happens when you run it

1. **Fit check (no agents, no cost).** The skill answers five questions about the problem and gives one verdict:

   | Verdict | Meaning | What happens |
   |---|---|---|
   | OVERKILL | There is an obvious answer | It answers you directly |
   | NOT READY | You have already decided, or key facts are missing | It says which, and stops |
   | QUICK | Worth one round only | It plans a one-round run |
   | RUN | Worth the full process | It plans a full run |

   Only you can override the verdict.

2. **Preparation.** It writes a short context pack (the facts the agents need), a rubric of three to five weighted criteria, and picks the lenses.

3. **One stop.** It shows you the verdict, the rubric, the lenses and the cost (how many agents, which models, roughly how long). Nothing runs until you say go. This is the moment to correct the rubric.

4. **The run.** It runs in the background:
   - **Generate:** one agent per lens writes an approach.
   - **Judge:** one agent scores every approach against the rubric and picks up to three survivors. It may merge ideas.
   - **Refine:** each survivor is improved.
   - **Red-team:** a fresh reviewer attacks each refined survivor.
   - **Decide:** one agent picks a winner and a runner-up, and lists the open risks.
   - **Third round (optional):** if the decision says the winner still has a fixable problem, it is repaired, reviewed again, and the decision is re-made.

5. **Report.** You get the recommendation, why it won, the runner-up, open risks, questions only you can answer, and what each round changed.

## How to use it

```
/ideate How should three partners split profits when each puts in different money and time?
```

Typing `/ideate` with nothing after it uses the problem already under discussion in the conversation.

| You type | What happens |
|---|---|
| `/ideate <problem>` | Fit check, then a full run if it is worth it |
| `/ideate -quick <problem>` | One round only: four approaches and a judge |
| `/ideate -deep <problem>` | Forces the third round |
| `/ideate haiku <problem>` | Cheaper generators (see Models below) |

**Good fits:** an open design or planning question with several workable routes, such as how to structure a feature, how to price something, or how to stage a migration.

**Poor fits:** a bug, a question with one right answer, or something you have already decided. The fit check should turn these away.

## Cost

| Mode | Agents |
|---|---|
| `-quick` | 5 |
| Full run | about 14 |
| Full run with third round | about 17 |

A failed agent is retried once, which can add a few. A full run takes tens of minutes on a small machine, because the Workflow tool limits how many agents run at once based on CPU count. In plumbing tests with the cheapest model on a toy problem, a 12-agent run used roughly 600,000 to 700,000 tokens; real runs on stronger models will cost more.

## Models

| Role | Default model |
|---|---|
| Idea generators | Sonnet |
| Refine | Sonnet |
| Judge, red-team reviewer, final decision | Opus |

The `haiku` argument switches the generators to Haiku. Use it only for problems that need no knowledge of your own systems, and use at least six lenses, because Haiku fails structured output more often.

## Files

| File | What it is |
|---|---|
| `SKILL.md` | The procedure Claude follows: fit check, preparation, the stop, running the script, checking and reporting the result |
| `ideate-workflow.js` | The Workflow script that runs the agents. Plain JavaScript |
| `README.md` | This file |

## Requirements

- **Claude Code with the Workflow tool.** The run is a Workflow script; without that tool the skill cannot run its agents.
- **Access to the models named above**, or edit the defaults at the top of `ideate-workflow.js`.

## Installing it somewhere else

Copy the whole `ideate` folder into `.claude/skills/` in a project, or into `~/.claude/skills/` for all projects. Nothing in it needs editing first.

The full record of each run is saved to a folder you name, or to `~/dl/ideate/` if you have a `~/dl/` folder, or otherwise to `~/ideate-runs/`. It is never saved inside a git repo.

## How failures are handled

- An agent that errors is retried once. An agent you skipped yourself is not retried.
- If a whole stage is lost, the run returns what it has, marked as partial, and keeps the earlier work.
- Any re-run needs your go, and should be costed as a full run.
- "Read-only" is an instruction given to the agents, not a technical lock. The skill compares `git status` before and after the run to catch any change.

## What has and has not been tested

Tested:

- Three end-to-end runs of the script with every agent on Haiku and a toy problem. The last run was clean.
- The fit check, on three sample problems (one each of OVERKILL, QUICK and NOT READY). All three verdicts were right.
- Two independent adversarial reviews of the skill and the script. Six major issues were found and fixed.

Not yet tested:

- **The quality of the ideas on the default models with a real problem.** The test runs proved the plumbing, not the output.
- `-quick` mode.
- The retry-after-error path, since it was last changed.
- The final wording of the fit check, which was tightened after its test.

## Limits

- It recommends; it does not decide for you. Check the winner's stated assumptions against what you know, because a false assumption invalidates the recommendation.
- The agents do not search the web. They work from the context pack, so missing facts in the pack mean weaker ideas.
- A run with only one surviving candidate has no runner-up.
