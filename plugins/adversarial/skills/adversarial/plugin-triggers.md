# Plugin triggers for the adversarial reviewers

Single source of truth for which security plugins a review should use, and when.
Read by `/adversarial` (Step 2b). Change the table HERE only.

**This table is an example, written for a Python web API (FastAPI, SQLAlchemy,
Alembic). Edit the paths and patterns for your own stack.** The named tools are
optional Claude Code plugins from the `trailofbits/skills` marketplace
(`sharp-edges`, `differential-review`, `variant-analysis`, `insecure-defaults`).
Without them the review still runs: a missing tool is reported as "tool
unavailable" and the reviewer carries on by reading the code.

The decision is made by the CALLER (the main thread), mechanically, from the
changed files. It is not left to the reviewer's judgement, and it is reported to
the user ("included: false-positive check, sharp-edges").

## Never for these

- `plan` target, or `-quick`: no plugins. Same cost and behaviour as before.
- A diff that matches no row below: no plugins.

## How to test the rows (cheap, no model)

For the files this thread touched, with `<base>` as the base ref:

```bash
git diff <base> -- <files> | grep -E '^\+' | grep -n -i -E '<pattern>' | head
```

Path rows match on the file path. Content rows match on ADDED lines only.

## The table

| Row | Matches (path or added-line pattern) | Reviewer uses (inline) | Caller follows up (main thread, after the report) |
|---|---|---|---|
| Auth, tenancy, secrets | paths `api/auth*`, `*deps*`, `*rls*`, `alembic/versions/*`; added lines `Depends(`, `jwt`, `cookie`, `password`, `secret`, `token`, `org_id`, `POLICY`, `ROW LEVEL` | the false-positive check (plain words, below) on every BLOCKER/MAJOR security finding | `variant-analysis:variants` on each CONFIRMED security finding (max 3) |
| Injection / process / files | added lines `text(`, `.execute(`, `subprocess`, `shell=True`, `os.system`, `open(`, `Path(`, `requests.`, `httpx.`, `urlopen` | the false-positive check as above | `variant-analysis:variants` as above |
| Config, env, defaults | added lines `os.environ`, `getenv`, `Settings`, `ENVIRONMENT`, `DEBUG`, `CORS`, `allow_origins`, `default=`, `.env` | none | `insecure-defaults:audit` scoped to the changed files only |
| New or changed API / config shape | added `@router.`, `APIRouter`, a new Pydantic `BaseModel`, a new settings field | `sharp-edges` | none |
| High-risk security diff | ANY security row above AND 100 or more changed lines in the matching files | `differential-review` (its adversarial-modeler agent) | none |

Variant analysis and insecure-defaults are multi-agent pipelines, which is why
the caller runs them and the reviewer does not.

The false-positive check is written out in plain words on purpose, and the
reviewer does it by reading the code. Do NOT swap it for a named verification
skill, in this file, in the dispatch prompt or in the relayed report: such a
skill can ship a completion hook that, once the skill is named in the calling
thread, blocks every later reply there unless a full proof-of-concept record is
on screen, which a read-only review never produces.

## The paragraph to append to the reviewer's prompt

Include only the lines for rows that matched. Fill `<SCRATCH>` with this
session's scratchpad directory.

```
TOOLS FOR THIS REVIEW (the caller selected these because the diff touches
<matched rows>):
- <for the false-positive check rows> Before you report a BLOCKER or MAJOR
  security finding, try to disprove it yourself by reading the code. Use no
  skill or tool for this step. For each such finding:
  1. Restate the claim in one sentence: who the attacker is, what they send
     and what they gain. If you cannot say it plainly, it is not a finding.
  2. Trace the value from where the attacker supplies it to the line you are
     worried about, citing file:line at every hop. Read each caller,
     dependency, middleware, database policy and validation on the way: an
     earlier check may make the bad case unreachable.
  3. Attacker control: can that login really set the value, or is it set by
     the server, a constant, or already validated?
  4. Protections: is there something that prevents it entirely (framework
     behaviour, a database constraint or row policy, a parametrised query),
     or only something that makes it harder?
  5. Real impact: what could they read, change or break that they could not
     already? Is the missing check the main control or a second layer?
  6. Argue the other side once: write the strongest reason this is NOT a bug,
     and check whether an existing test already covers the case.
  Then label it. "Holds": keep it, CONFIRMED only if you read every hop.
  "Could not verify": keep it as SUSPECTED and name the hop you could not
  read. "Does not hold": drop it and list it under "Rejected on verification"
  with the one-line reason. Reading only: do not build or run any exploit or
  proof of concept.
- <for the sharp-edges row> Run the `sharp-edges` skill on the new or changed
  API or config shape.
- <for the differential-review row> Use the `differential-review` skill on this
  diff, including its adversarial-modeler agent.
If a named skill is not available to you, write "tool unavailable: <name>" in
the report and continue by reading the code. Never invent a tool result.
Your read-only rule has ONE exception: these tools may write scratch output
under <SCRATCH> and nowhere else. Never write into the repository.
```

## After the report (caller)

Run the "Caller follows up" column from the main thread, one at a time, with
output under the scratchpad directory. Fold what it finds into the relayed
report, labelled with the tool that found it. Do not upgrade a SUSPECTED finding
because a tool ran.
