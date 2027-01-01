# claude-skills

Claude Code skills I actually use every day, published as a plugin
marketplace — each skill is its own independently installable plugin, so you
take exactly the one you want and nothing else.

## Install

```
/plugin marketplace add rupertvdb/claude-skills
/plugin install adversarial@claude-skills
/plugin install ideate@claude-skills
/plugin install newthread@claude-skills
/plugin install second-opinion@claude-skills
/plugin install deep-audit@claude-skills
/plugin install smoke-gate@claude-skills
/plugin install convert-for-fable@claude-skills
/plugin install eli5@claude-skills
/plugin install stepbystep@claude-skills
/plugin install lay-foundations@claude-skills
```

Then invoke it as **`/adversarial:adversarial`** (Claude Code namespaces plugin
skills as `plugin:skill` to prevent collisions), or just ask in plain English —
"red-team this", "poke holes in what we just did" — and the skill triggers
itself.

## What's in here

| Plugin | What it does |
|---|---|
| [`adversarial`](plugins/adversarial/skills/adversarial/SKILL.md) | `/adversarial:adversarial` dispatches a fresh, hostile, **read-only** reviewer against the code or plan your session just produced. The reviewer runs in an isolated subagent with a cold context (it never sees the thread's rationalisations) and is pinned to a strong model (Opus by default). It returns ranked findings (BLOCKER / MAJOR / MINOR, each with a concrete failure scenario) and a SHIP / FIX-FIRST / RETHINK verdict. It also checks for reinvented code and for breaks of your project's decided standards. `/adversarial:adversarial-setup-project` surveys how your project does recurring things (filters, tables, pop-ups, routes, errors), asks you which variant is the standard, and writes the standards map the reviewer reads. |
| [`ideate`](plugins/ideate/skills/ideate/README.md) | `/ideate:ideate` is for a tricky, open-ended problem where several approaches are plausible and a wrong choice is costly. Independent agents each propose an approach through a different lens, a judge scores them against a rubric you agree first, the best are refined and red-teamed, and you get a recommendation, a runner-up and the open risks. It starts with a fit check that can say the problem is not worth a run. Recommendation only. Needs Claude Code's Workflow tool. |
| [`newthread`](plugins/newthread/skills/newthread/SKILL.md) | `/newthread:newthread` retires a long session cleanly. It checks the thread's real state against git, writes a one-page handoff file (done, in flight, decisions not to reopen, next steps) outside the repository, and hands back a paste-ready prompt so a fresh session carries on without the history. |
| [`second-opinion`](plugins/second-opinion/skills/second-opinion/SKILL.md) | `/second-opinion:second-opinion` runs the same full security and code-health review of a branch, PR or path twice, independently, on two different strong models, each in its own isolated subagent reading a clean checkout. It verifies the serious findings against the code and merges the two into one report that marks what both found. Report-only. |
| [`deep-audit`](plugins/deep-audit/skills/deep-audit/SKILL.md) | `/deep-audit:deep-audit` audits a whole codebase that has grown through many AI sessions. Two small scripts index every function (exact copies, near copies, re-invented helpers) and count "same job, many ways" patterns; workers then review area by area, the top findings are verified, and you get an assessment and a sequenced remediation plan. It asks before spending. Report-only. |
| [`smoke-gate`](plugins/smoke-gate/skills/smoke-gate/SKILL.md) | `/smoke-gate:smoke-gate` decides whether the work in this thread actually needs a browser smoke test (front-end files touched, or a new or changed user-facing flow), shows its reasoning, and waits for your go. On a yes it uses your project's own smoke script if there is one, otherwise it agrees a short list of flows with you and runs them at desktop and phone width, checking the console and network requests too. Needs a browser tool such as the Playwright plugin to run the smoke itself; without one it hands you the flows as a manual checklist. |
| [`convert-for-fable`](plugins/convert-for-fable/skills/convert-for-fable/SKILL.md) | `/convert-for-fable:convert-for-fable` checks whether a plan or spec is ready for, and worth, the top-tier Claude model. If it is, it recommends a build route (switch this thread, a fresh thread, a background agent, or a split by phase) and writes a self-contained handoff brief. If not, it says what would change the answer. |
| [`eli5`](plugins/eli5/skills/eli5/SKILL.md) | `/eli5:eli5` re-explains the previous reply in plain language: one analogy kept up throughout, a cause-and-effect chain, where the analogy breaks, and the original question carried forward so you can still answer it. Written for a smart adult who is new to that technical layer. |
| [`stepbystep`](plugins/stepbystep/skills/stepbystep/SKILL.md) | `/stepbystep:stepbystep` turns the next stage of a build, deploy, install or migration into a short numbered list of things you do: one action per step, the exact thing to paste and where, what you should see, and the safety step before anything risky. It writes instructions and does not run them. |
| [`lay-foundations`](plugins/lay-foundations/skills/lay-foundations/README.md) | `/lay-foundations:lay-foundations check` reads a git project and answers one question: could a stranger with a fresh machine and only the README get it running in one sitting? A plain bash scan looks for machine paths, host names, secret-shaped strings, undocumented settings and CI tied to a private runner; the skill then reads the code to sort real findings from false alarms, walks the README step by step without running anything, and marks twenty platform layers (tenancy, permissions, audit log, backups, metering and more) as built, partly built, seam, missing or not needed. It never changes your code. Setup mode for new projects is not built yet. |

More coming — each future skill lands as its own plugin in `plugins/`.

## Why /adversarial

Self-review fails for a predictable reason: the context that produced the work
also contains all the reasoning that convinced you it was right. A reviewer
reading the same thread inherits that anchoring. `/adversarial` breaks the
anchor two ways: the reviewer starts **cold** (fresh context, sees only the
artifact), and it's **framed hostile** ("assume it is wrong until the code
proves otherwise"). In practice this catches the class of bug the author is
structurally blind to — the hidden assumption, the unhandled partial failure,
the auth gap that "obviously" couldn't happen.

## Make it yours

A skill is just a markdown file of instructions, so you can fork it for your
own codebase. In your project, ask Claude:

> Copy the adversarial skill from the installed plugin into this project's
> `.claude/skills/` folder and adapt it for \<what your project is\>. Make the
> reviewer specifically hunt for \<your project's invariants, e.g. "every
> query must be scoped to the logged-in user"\>.

The fork is versioned with your repo, survives plugin updates, and invokes as
plain `/adversarial` (project skills aren't namespaced). Don't edit the
installed plugin copy directly — it lives in Claude Code's plugin cache and
gets overwritten on update.

For a one-off, no fork needed: extra words after the command are passed to the
reviewer as a scope hint, e.g.
`/adversarial:adversarial focus on auth and tenant isolation`.

## Is this safe to install?

Reasonable question to ask of anything you add to your agent. Here's exactly
what you're installing:

- **A skill is a plain markdown file of instructions** — read the whole thing
  before installing: [SKILL.md](plugins/adversarial/skills/adversarial/SKILL.md).
  There are **no hooks and no MCP servers** in this repo, and nothing runs on
  install. The code files are few and readable:
  [`ideate-workflow.js`](plugins/ideate/skills/ideate/ideate-workflow.js), which
  Claude Code's Workflow tool runs to start the `/ideate` agents;
  [`function_index.py` and `pattern_census.py`](plugins/deep-audit/skills/deep-audit/scripts/),
  two read-only Python scripts (standard library only) that `/deep-audit` runs
  over a checkout to index functions and count patterns;
  [`scan.sh`](plugins/lay-foundations/skills/lay-foundations/scan.sh), a bash
  script that `/lay-foundations` runs to read your project's tracked files (the
  test scripts and sample projects beside that skill are never run by it); and
  [`scripts/check-private-terms.sh`](scripts/check-private-terms.sh), a
  maintainer check that no plugin installs or runs. All but the last
  run only when you use their skill.
- A skill only *instructs* Claude; every action Claude then takes still goes
  through Claude Code's normal permission prompts on your machine.
- `/adversarial`, `/ideate`, `/second-opinion` and `/deep-audit` are
  **report-only by design**: their agents are told not to edit files, and each
  skill ends at a report or a recommendation, written outside your repository.
  `/second-opinion` and `/deep-audit` read a temporary clean checkout (a git
  worktree) and remove it afterwards. `/newthread` writes one handoff file,
  and may update one note if your assistant keeps a memory folder.
  `/lay-foundations` changes nothing in your code; if your project has no
  `READINESS.md` it offers to write one, and does so only if you say yes.
  `/eli5` and `/stepbystep` only write text in the chat. `/convert-for-fable`
  writes its brief in the chat or to a file outside your repository, and starts
  a build agent only if you then say go.
  `/smoke-gate` drives a browser only after you say go, does not submit, send,
  pay or delete on a live site without a yes for that step (your project's own
  smoke script included), and stops any local server it started.
  `/adversarial-setup-project` writes one thing, the standards map under
  `docs/architecture/standards/`, on its own branch, and stops before pushing.
- The `/adversarial` security rows can use optional plugins from the
  `trailofbits/skills` marketplace. Without them the review still runs and says
  which tool was unavailable.

## License

MIT — see [LICENSE](LICENSE).
