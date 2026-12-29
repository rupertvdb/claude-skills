# claude-skills

Claude Code skills I actually use every day, published as a plugin
marketplace — each skill is its own independently installable plugin, so you
take exactly the one you want and nothing else.

## Install

```
/plugin marketplace add rupertvdb/claude-skills
/plugin install adversarial@claude-skills
/plugin install ideate@claude-skills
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
  install. Two files are code, and both are short enough to read:
  [`ideate-workflow.js`](plugins/ideate/skills/ideate/ideate-workflow.js), which
  Claude Code's Workflow tool runs to start the `/ideate` agents (it runs only
  when you use that skill), and
  [`scripts/check-private-terms.sh`](scripts/check-private-terms.sh), a
  maintainer check that no plugin installs or runs.
- A skill only *instructs* Claude; every action Claude then takes still goes
  through Claude Code's normal permission prompts on your machine.
- `/adversarial` and `/ideate` are **report-only by design**: their agents are
  told not to edit files, and each skill ends at a report or a recommendation.
  `/adversarial-setup-project` writes one thing, the standards map under
  `docs/architecture/standards/`, on its own branch, and stops before pushing.
- The `/adversarial` security rows can use optional plugins from the
  `trailofbits/skills` marketplace. Without them the review still runs and says
  which tool was unavailable.

## License

MIT — see [LICENSE](LICENSE).
