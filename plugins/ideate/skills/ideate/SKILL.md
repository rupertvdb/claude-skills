---
name: ideate
description: Use when the user types /ideate, or asks to "ideate on this", "run the idea rounds", "get me several approaches and pick the best", "multi-agent brainstorm", or has a tricky, open-ended problem to assess or plan where several different approaches are plausible and a wrong choice is costly. Starts with a fit check that can say the problem is not worth it. Recommendation only, never edits code. Args: the problem (or nothing, to use the problem under discussion in this thread), -quick for one round, -deep to force a third round, haiku for context-free problems.
---

# /ideate: several angles, a judge, and rounds of repair

One model asked for "ideas" returns the same handful of obvious ones however
many times it is asked. Good ideas come from two things this skill sets up on
purpose: **different starting angles** (each generator is given one lens and
told to commit to it) and **criticism from someone who did not write the
idea** (a judge with a rubric, then a fresh reviewer whose only job is to
break the survivors).

It ends in a recommendation. It never edits code, writes a spec or opens a PR.

**Not the same as a brainstorming interview.** A brainstorming skill (for
example `superpowers:brainstorming`, if it is installed) interviews the user
and ends in a design for something to build. This one hands a stated problem
to independent agents and returns a ranked answer. When the user types
`/ideate` or asks for the idea rounds, this skill runs and a brainstorming
interview does not. If the recommendation is then built, whatever
brainstorming and planning steps normally apply to a build still apply.

## Args

| Arg | Effect |
|---|---|
| (none) | The problem is the one under discussion in this thread. Full run after the fit check and the user's go. |
| free text | The problem to work on. |
| `-quick` | One round: 4 lenses and a judge, 5 agents. No refine, no red-team. |
| `-deep` | Forces the third round (repair the winner against its review, review again). |
| `haiku` | Generators run on Haiku. Only for problems that need no local facts. |

`-quick` and `-deep` together: `-quick` wins. Say so in step 3. `-deep` with
a QUICK verdict: the user asked for the full version, so build six lenses and
run it in full with the third round forced, and say in step 3 that the
verdict was QUICK.

Haiku generators fail to return a well-formed idea more often than Sonnet
ones. A failed generator is retried once and then left out, so with `haiku`
use at least six lenses.

## The steps

1. Fit check (no agents). Verdict before anything is spent.
2. Context pack, rubric and lenses, built by you in this session.
3. **One stop**: show the verdict, rubric, lenses and cost. Wait for the user's go.
4. Run the workflow script.
5. Check the result and the winner's cheap-to-check assumptions.
6. Report, and save the full record.

## Step 1: fit check

Answer these five from what is in the thread and a short look around: a few
searches of the project's docs and the code in question, minutes of work.
With no project in play, the thread alone is enough. Spawn nothing.

| # | Question | How to tell |
|---|---|---|
| 1 | **Open-ended?** | You can name three approaches that differ in kind, not three versions of one. |
| 2 | **Costly to get wrong?** | Undoing a wrong choice would take more than about a day, or it touches data, money, security or customers. |
| 3 | **Still undecided?** | Search the project's decisions log, recent handoff notes and specs for the topic. A decision already made is not reopened by this skill. |
| 4 | **Groundable?** | The facts the generators need can be written down now. A fact only the user or another person knows is asked for first. |
| 5 | **Is "best" stateable?** | You can draft three to five criteria the user would plausibly agree with. Drafting is enough here; the user agrees them in step 3. |

Then give exactly one verdict. Take the first row that applies, top to bottom:

| Verdict | When | What you do |
|---|---|---|
| **NOT READY** (decided) | 3 fails | Stop. Give the existing decision and its link. |
| **OVERKILL** | 1 is no (the answer is obvious, or there is really one approach) | Stop. Say so in one line and answer the question directly in the same reply. |
| **NOT READY** (missing) | 4 or 5 fails | Stop. List every missing fact as a question the user can answer in a line. |
| **QUICK** | 1 is yes, 2 is no | Go to step 2 with 4 lenses. The run is a quick run: `"quick": true` in step 4, exactly as if `-quick` had been typed. |
| **RUN** | 1 and 2 are yes | Go to step 2. |

OVERKILL and NOT READY end the turn here, with that message. RUN and QUICK
send no message yet: build step 2 and give the verdict at the one stop in
step 3.

The verdict is advice. Only the user overrides it; you do not talk yourself
from OVERKILL to RUN. Each stopping message ends with the override the user
can give: "run it anyway" for OVERKILL, "run it on stated assumptions" for
missing facts (the assumptions then go in the context pack, labelled as
assumptions). For QUICK, the step 3 message also offers "or I just answer
directly", and "run the full version" if the user wants the rounds anyway.
If they choose the full version, rebuild the lens set to six and quote the
full-run cost before starting.

## Step 2: context pack, rubric, lenses

**Context pack.** One block of text that every agent receives, so no
generator has to guess how things work. Put in it: the constraints, how the
relevant part works today (short excerpts, with file paths the agents may
open), what has been tried or ruled out, and numbers that matter. Aim for
one to three screens. Leave out secrets, `.env` contents and personal data.
A problem that needs no local facts gets an empty pack, and is the only case
where Haiku generators are a good choice.

**Rubric.** Three to five rows, each `{criterion, weight, meaning}`, weight 1
to 3. Start from these and change them to suit the problem:

| Criterion | Meaning |
|---|---|
| Solves the real problem | Fixes the cause the user cares about, not a nearby easier one. |
| Fits what exists | Reuses current parts and patterns; little that is new to learn or run. |
| Effort | Less build and upkeep scores higher. |
| Risk | Fewer and smaller ways to go wrong. |
| Reversible | Cheap to back out if it turns out wrong. |

**Lenses.** Six for a full run (up to eight for a wide problem), four for a
quick run. Each is `{key, brief}`. Choose from this menu, always include one
of the two contrarian lenses, and write one or two lenses specific to the
problem where the menu misses an obvious angle.

| Key | Brief |
|---|---|
| `smallest-change` | The least new stuff: reuse what already exists. |
| `cheapest` | The lowest cost to build and to run. |
| `most-robust` | The fewest ways to fail, even if it costs more. |
| `simplest-to-run` | One person can operate and explain it. |
| `prior-art` | How this is normally solved elsewhere; the standard answer. |
| `staged` | The thinnest first slice that is useful alone, with later slices named. |
| `user-first` | Start from what the person using it sees and work backwards. |
| `long-game` | What we would want in a year, or at ten times the size. |
| `remove-the-problem` (contrarian) | Change the requirement so the problem goes away. |
| `inversion` (contrarian) | List what would guarantee failure, then design to avoid each. |

## Step 3: the one stop

In one message give: the verdict with its one-line reason, the rubric, the
lens keys, and the cost. Then wait for the user's go. The rubric decides what
"best" means, so the user sees it before the run, not after.

State the cost as a count, the models and a rough time, for example: "6
generators on Sonnet, then a judge, and a refine and a red-team for each of
up to 3 survivors, then a decision: about 14 agents, up to 17 if a third
round is needed. Judge, red-team and decision on Opus. Agents run a few at a
time (two at a time on a 4-core machine), so expect tens of minutes, not
seconds."

Agent counts: a quick run is lenses + 1. A full run is lenses + 1 + 2 ×
survivors + 1, and a third round adds 3. Survivors are capped at 3, or 2 when
there are more than six lenses. An agent that errors is retried once, so a
rough run can add a few to these numbers. An agent the user skips is not
retried.

## Step 4: run it

Call the Workflow tool with `scriptPath` set to `ideate-workflow.js` in this
skill's base directory (the path printed at the top when this skill loaded)
and `args` as a JSON object, not a string:

```json
{
  "problem": "…stated so a stranger could answer it…",
  "contextPack": "…",
  "rubric": [{"criterion": "Fits what exists", "weight": 2, "meaning": "…"}],
  "lenses": [{"key": "smallest-change", "brief": "…"}],
  "quick": false,
  "generatorModel": "sonnet",
  "thirdRound": "auto"
}
```

| Setting | When |
|---|---|
| `"quick": true` | The user passed `-quick`, or the verdict was QUICK and the user did not ask for the full version. |
| `"thirdRound": "always"` | The user passed `-deep`. |
| `"generatorModel": "haiku"` | The user passed `haiku`. |

Leave the judge, red-team and decision on their default (Opus): a critic
weaker than the author misses what the author missed.

**Read-only is an instruction, not a lock.** Every agent is told not to
change files and not to use the web, but workflow agents do hold write tools
and they start in this session's working directory. Before the run, note
`git status --short` for that directory if it is a repo. Step 5 compares.

The run is in the background. Tell the user it has started and stop; the
result arrives as a notification. Do not also brainstorm the problem yourself
while it runs.

## Step 5: check before you present

The result has `status`, `round1`, `round2`, `round3`, `finalCandidates`,
`decision`, `failures` and `agentsRun`. Candidates carry an id (A, B, C), and
the decision names its recommendation and runner-up by that id.

1. **`status` is `partial`, or the Workflow tool reports an error.** Some
   stage failed or was skipped. `stoppedAt` and `failures` say which. Report
   what exists (the ideas, the scores, the reviewed candidates) and say
   plainly that there is no decision, or write the recommendation yourself
   from the reviewed candidates and label it as yours, not the run's. Then
   stop. Running again, fresh or resumed, needs the user's go. A resume
   (`resumeFromRunId` with the same `scriptPath` and `args`) replays agents
   only up to the first one that failed; that one and every agent after it
   run again, so quote it as up to a full run.
2. **Nothing was changed.** If you noted `git status --short` in step 4, run
   it again. Anything new that the run made is reported to the user, not
   quietly removed.
3. **Assumptions.** Find the recommended candidate in `finalCandidates` by
   `decision.recommendation.candidate_id`. Take its `refined.assumptions` and
   its `redteam.findings`. Check each one that a short look in the repo or
   docs can settle. Mark the rest "not checked".
4. **A false assumption changes the report.** Say so at the top. If it breaks
   the winner, present the runner-up as the recommendation, with the reason.
   If the runner-up is `none`, say there is no reviewed alternative and that
   the run produced no usable recommendation.
5. **`decision.another_round.needed` is still true** (after a third round, or
   with the third round off). No further round runs. Report its reason as the
   first open risk.
6. **`decision.recommendation.survives_review` is false.** No candidate is a
   good answer. Lead with that.

A quick run returns `round1` only. You write the recommendation from its
score table and shortlist, and you say it is a one-round result: nothing was
refined or attacked.

## Step 6: the report

Reply with these parts, in this order, in plain English:

1. **Recommendation**: what to do, in three to six lines, and the confidence
   the decision gave with its reason.
2. **Why it won**: the round-1 scores of the ideas each candidate was built
   from (each candidate's `sourceScores`; a merged candidate has no score of
   its own), and the one or two criteria that separated them.
3. **Runner-up**: what it was and the specific reason it lost. If the
   decision says `none` (only one candidate got through review), say there
   was no reviewed runner-up and which candidate was lost, from `failures`. An idea
   dropped in round 1 is never presented as the runner-up.
4. **Open risks**: what the red-team raised that still stands. A candidate
   marked `unrefined` is called out as such.
5. **Questions for you**: only the ones the user alone can answer.
6. **What each round changed**: one line per round.
7. **Run facts**: agents run, models, every entry in `failures` as it is,
   assumptions checked and not checked.

For a quick run, parts 3 and 4 come from the judge's shortlist and its listed
weaknesses, and are labelled "not reviewed".

Save the full record (the problem, context pack, rubric, every idea, the
scores, each refined proposal with its review, and the decision) to
`<folder>/YYYY-MM-DD-<slug>.md` and link it. Pick `<folder>` by the first of
these that applies: a folder the user named; `~/dl/ideate/` when `~/dl/`
exists; otherwise `~/ideate-runs/`. Create it if it is missing. Never save
inside a git repo. The chat reply is the summary; the file is what a later
thread reads.

## Common mistakes

| Mistake | Instead |
|---|---|
| Many generators, one prompt | One lens each. Six angles beat thirty copies. |
| Generators with no facts | Build the context pack first, or the ideas ignore how the system works. |
| Rubric written after seeing the ideas | The user agrees the rubric in step 3, before the run. |
| Running it on an obvious question | OVERKILL, and answer directly. |
| Reopening a decision already made | NOT READY, with the link to the decision. |
| QUICK verdict run as a full run | QUICK means `"quick": true`: 5 agents, as quoted. |
| Presenting the decision unchecked | Step 5: status, changes and the cheap assumptions are checked first. |
| A failed run started again from scratch | Resume with `resumeFromRunId`, or report what exists. |
| Round after round | Three rounds at most. A third runs only for a new kind of problem, or on `-deep`. |
