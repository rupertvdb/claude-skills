# Coverage map

The twenty platform layers that `/lay-foundations` checks, and the format of
the readiness file a project keeps.

The promise behind this map is "every base is covered or visibly decided". It
is not "everything is built". A project is in good shape when each layer below
has one honest mark and a reason.

## Packs

Every project has the **Core** pack. Four more packs switch on only when a
plain fact about the project is true.

| Pack | It is on when | What it adds |
|---|---|---|
| Core | Always. | A stranger can install, run and test the project from the README alone. |
| Customer data | The project stores data that belongs to customers, or to more than one organisation. | Each organisation's data is walled off from the others, can be exported and deleted, and every change is recorded. |
| Logins and roles | People sign in, and different people may do different things. | Users, invites and roles per organisation, and one place that decides who may do what. |
| Hosted | The project runs as a service on a server that other people reach. | Logs that say whose request it was, backups with a tested restore, and marked places for alerts, jobs and rollback. |
| Paid and AI | The project calls a service that costs money per use, or an AI model. | A record of every paid call, and one module that all AI calls go through. |

The "Any" pack in the tables below means: the layer applies as soon as any
pack beyond Core is on.

## The sorting rule

Each layer gets a default mark from one rule.

- **Built now**: adding it later would mean reworking every feature written in
  the meantime, and it costs about a day or less at the start.
- **Seam**: it can plug in later at one marked place, without touching the
  features.
- **Not needed yet**: it only makes sense once there is a real buyer.

A project may depart from a default. It then says so in its readiness file,
with a reason and a date.

## Marks

In the readiness file a layer has one of three marks: `built now`, `seam only`
or `not needed`.

In a check report a layer, or each part of it, has one of six marks:

| Mark | Meaning | The report must give |
|---|---|---|
| Built | Everything under "built looks like" is there and the features go through it. | A file and line. |
| Partly built | The layer exists and some features go through it, but part of "built looks like" is absent. | A file and line for what exists, and a named list of what is missing. |
| Seam | Not built, but there is one marked place where it will plug in. | A file and line, and one sentence on why adding it later would not touch the features. |
| Missing | Not built and no seam. | What was searched for. |
| Not needed | The readiness file says so, with a reason and a date. | The line in the readiness file. |
| Could not tell | The evidence is unclear. | What is unclear. |

No "Built", "Partly built" or "Seam" without a file and line. "Could not tell"
is an honest answer and is never rounded up.

"Partly built" exists only in reports. The readiness file keeps its three
marks: the owner decides whether a partly built layer is recorded as
`built now` (with what is still missing in the `Reason` column), `seam only`
or `not needed`. A layer recorded as `built now` that a check finds only
partly built is reported as drift.

Marks are counted by part: twenty layers, five of them with two parts, is 25
parts. When parts of a project are in different states (two databases, say),
a report may split any layer further, one mark per named part.

## The twenty layers

Five layers have two parts with different defaults (13, 14, 17, 18 and 20).
The first part is the one that is costly to add later, except in layer 14,
where backup and restore was added as the second part so that the meaning of
existing readiness files does not change.

| # | Layer | Pack | Default |
|---|---|---|---|
| 1 | Runs on a clean machine | Core | Built now |
| 2 | Release engineering | Core | Built now |
| 3 | Security basics | Core | Built now |
| 4 | Settings and switches as data | Core | Built now |
| 5 | Accessibility basics | Core | Built now |
| 6 | Tenancy and data isolation | Customer data | Built now |
| 7 | Data lifecycle | Customer data | Built now |
| 8 | Audit log | Customer data | Built now |
| 9 | Identity | Logins and roles | Built now |
| 10 | Permissions through one function | Logins and roles | Built now |
| 11 | SSO and MFA | Logins and roles | Seam |
| 12 | Admin and support console | Logins and roles | Seam |
| 13 | Observability | Hosted | Logs carrying the organisation id: built now. Alerts and a status page: seam. |
| 14 | Staging and rollback | Hosted | Staging and rollback: seam. Backup and restore: built now. |
| 15 | Background jobs | Hosted | Seam |
| 16 | Notifications | Hosted | Seam |
| 17 | Metering and billing | Paid and AI | Metering: built now. Billing: seam. |
| 18 | AI governance | Paid and AI | One router: built now. Evaluations: seam. |
| 19 | Approvals, public API and integrations | Any | Seam |
| 20 | Outside promises | Any | The list of legal documents: seam. Certification, pen test, uptime promises: not needed yet. |

### 1. Runs on a clean machine

- **Pack:** Core. **Default:** built now.
- **Built looks like:** the README has install, run and test steps that use
  only files in the repo and named public tools. No machine path, host name or
  user name is written into code or config. Every setting comes from the
  environment, and an example env file lists each one with a note on where to
  get the value. There is a licence file.
- **An acceptable seam:** none. This layer is the bar itself.
- **Evidence to search for:** the README steps (the paper walk); the scan's
  `files-present`, `hard-path`, `hard-host`, `env-undocumented`,
  `outside-import` and `overlay` checks.

### 2. Release engineering

- **Pack:** Core. **Default:** built now.
- **Built looks like:** CI runs on every push, on a standard hosted runner or
  in a container, from a clean checkout. If there is a database, a CI job
  builds it from empty by running the migrations, and migrations reach a real
  environment through a pipeline step, not by hand. Dependencies are locked.
- **An acceptable seam:** none for CI itself. A project with no database has
  nothing to migrate and says so.
- **Evidence to search for:** workflow files and their `runs-on` lines; a
  database service or a migration step in CI; a lock file; the scan's
  `ci-runner` and `files-present` checks.

### 3. Security basics

- **Pack:** Core. **Default:** built now.
- **Built looks like:** no secret in the repo; secrets come only from the
  environment. Each database or service login has just the rights it needs
  (the app does not log in as the database owner or superuser). Something
  checks dependencies for known holes: a scheduled job, a bot, or a CI step.
- **An acceptable seam:** none for secrets handling. Dependency scanning may
  be a seam only if the README names the command to run by hand.
- **Evidence to search for:** the scan's `secret-file`, `secret-shape` and
  `superuser-login` checks; connection strings; a dependency-scanning workflow
  or config file.

### 4. Settings and switches as data

- **Pack:** Core. **Default:** built now.
- **Built looks like:** limits, feature switches and other tunable values are
  read from one settings module or table. When the customer-data pack is on,
  they can differ per organisation. Features ask that one place; they do not
  carry their own constants.
- **An acceptable seam:** one settings module that today returns fixed values
  but takes the organisation as an argument, so per-organisation values can
  arrive later without touching callers.
- **Evidence to search for:** a settings or config module; a settings table in
  the migrations; feature code that reads limits from it; magic numbers and
  switch names scattered in feature code (a sign it is missing).

### 5. Accessibility basics

- **Pack:** Core. **Default:** built now.
- **Built looks like:** the project's written standards cover the basics
  (labels on form fields, keyboard use, contrast, text alternatives), and the
  shared interface components follow them. A project with no user interface
  at all (a library, a command-line tool, a service with no screens) marks
  this "not needed" with that reason; a check may give the same mark, with
  the same reason, when there is no readiness file.
- **An acceptable seam:** a short written standard that new screens must
  follow, even if older screens have not been brought up to it.
- **Evidence to search for:** a standards or contributing document that
  mentions accessibility; labels and roles in shared components; an
  accessibility check in the test or lint setup.

### 6. Tenancy and data isolation

- **Pack:** Customer data. **Default:** built now.
- **Built looks like:** every customer table has an organisation column. The
  database itself keeps organisations apart (in Postgres: row-level security
  switched on and forced on every customer table), so a missed filter in the
  code cannot leak. Unique keys include the organisation. Ids are random, not
  a counting sequence. There is a test that signs in as a second, fake
  organisation and proves it sees nothing of the first.
- **An acceptable seam:** none. Adding this later means touching every table
  and every query.
- **Evidence to search for:** the migrations; the scan's `table-no-org`,
  `no-row-security`, `unique-no-org`, `counting-id` and `superuser-login`
  checks; a two-organisation test.

### 7. Data lifecycle

- **Pack:** Customer data. **Default:** built now.
- **Built looks like:** one organisation's data can be exported and can be
  deleted, by a command or a screen. Backups exist, and a restore has been
  carried out at least once and written down. (When the hosted pack is on,
  backup and restore is marked as the second part of layer 14 and is not
  marked again here.)
- **An acceptable seam:** export and delete written as one function per
  organisation that is not yet wired to a screen.
- **Evidence to search for:** an export and a delete command, route or
  script that takes an organisation; a backup and restore document (the
  scan's `no-backup-doc` check when the hosted pack is on); a note of a
  restore that was actually done.

### 8. Audit log

- **Pack:** Customer data. **Default:** built now.
- **Built looks like:** one append-only table records who changed what and
  when, and every write goes through the one function that fills it.
- **An acceptable seam:** none that is honest. A log added later has a hole
  for everything written before it.
- **Evidence to search for:** an audit or events table in the migrations; the
  one function that writes to it; writes in feature code that skip it.

### 9. Identity

- **Pack:** Logins and roles. **Default:** built now.
- **Built looks like:** users belong to organisations through a membership
  that carries a role. New people join by invite. Passwords are hashed, or
  sign-in is handed to a provider.
- **An acceptable seam:** none for the membership model. Invite emails may be
  a seam (see layer 16).
- **Evidence to search for:** users, memberships and invites tables; sign-in
  and invite routes; password hashing.

### 10. Permissions through one function

- **Pack:** Logins and roles. **Default:** built now.
- **Built looks like:** every "may this person do this" question is answered
  by one function or module. Route and screen code calls it and never tests a
  role by hand.
- **An acceptable seam:** none. Scattered role tests are exactly the thing
  that is costly to gather up later.
- **Evidence to search for:** the one permission function and its callers;
  the scan's `scattered-permission` count per file.

### 11. SSO and MFA

- **Pack:** Logins and roles. **Default:** seam.
- **Built looks like:** sign-in through an outside identity provider works,
  and a second factor can be required.
- **An acceptable seam:** sign-in goes through one module, so another way of
  proving who someone is can be added there without touching the features.
- **Evidence to search for:** the sign-in module; provider or second-factor
  settings; a marked place or note saying where they will plug in.

### 12. Admin and support console

- **Pack:** Logins and roles. **Default:** seam.
- **Built looks like:** staff can look up an organisation and its users, and
  act for them in a way that is itself recorded.
- **An acceptable seam:** a staff role exists in the permission function, and
  the audit log can record "acting for", even though no console is built.
- **Evidence to search for:** a staff or support role; admin routes; an
  "acting for" field in the audit log.

### 13. Observability

- **Pack:** Hosted. **Default:** logs carrying the organisation id are built
  now; alerts and a status page are a seam.
- **Built looks like:** every request and job logs through one logger that
  adds the organisation id and a request id. Errors are reported somewhere a
  person will see them.
- **An acceptable seam (alerts and status page):** one error-reporting hook
  that today only logs, where an alerting service can be attached.
- **Evidence to search for:** the logging setup; the organisation id being
  attached; an error hook; alert rules or a status page.

### 14. Staging and rollback

- **Pack:** Hosted. **Default:** staging and rollback are a seam; backup and
  restore is built now.
- **Built looks like:** a second environment receives each release first, and
  there is a tested way to go back one release. Second part, backup and
  restore: whatever the service stores is backed up on a schedule, the steps
  to restore are written down, and a restore has been carried out at least
  once. This part applies to every hosted project, with or without customer
  data.
- **An acceptable seam:** the deploy takes the environment as a setting, and
  releases are built as numbered artefacts, so a staging step can be added in
  the pipeline alone.
- **An acceptable seam (backup and restore):** none once the service holds
  anything that cannot be rebuilt from the repo. A service that stores
  nothing says so and marks the part "not needed".
- **Evidence to search for:** deploy workflows; environment names in config;
  release tags or image tags; a rollback note; a backup and restore
  document (the scan's `no-backup-doc` check); a note of a restore that was
  actually done.

### 15. Background jobs

- **Pack:** Hosted. **Default:** seam.
- **Built looks like:** slow work runs in a queue with retries, and each job
  carries the organisation it belongs to.
- **An acceptable seam:** slow work is called through one "run later"
  function that today runs it in line.
- **Evidence to search for:** a queue or worker; the one "run later"
  function; slow calls made directly inside request handlers.

### 16. Notifications

- **Pack:** Hosted. **Default:** seam.
- **Built looks like:** email and other messages go out through one module,
  with templates, and each person can choose what they receive.
- **An acceptable seam:** one "notify" function that every feature calls,
  which today only logs or sends plain email.
- **Evidence to search for:** the notify module; mail settings in the example
  env file; mail sent directly from feature code.

### 17. Metering and billing

- **Pack:** Paid and AI. **Default:** metering is built now; billing is a
  seam.
- **Built looks like:** every paid call writes a usage row saying which
  organisation, which service, how much and when. Billing turns those rows
  into invoices.
- **An acceptable seam (billing):** the usage rows exist and nothing yet
  charges for them.
- **Evidence to search for:** a usage table; the one place that writes to it;
  the scan's `direct-vendor-call` count per file (calls that skip it).

### 18. AI governance

- **Pack:** Paid and AI. **Default:** one router is built now; evaluations
  are a seam.
- **Built looks like:** every AI call goes through one module that picks the
  model, records the call and applies limits. Evaluations test the prompts
  against known cases.
- **An acceptable seam (evaluations):** prompts live in one place and the
  router records inputs and outputs, so test cases can be replayed later.
- **Evidence to search for:** the router module and its callers; vendor
  libraries imported anywhere else; a folder of evaluation cases.

### 19. Approvals, public API and integrations

- **Pack:** Any. **Default:** seam.
- **Built looks like:** risky actions wait for a second person; outside
  systems can call a documented, versioned API with their own keys.
- **An acceptable seam:** actions are functions separate from the screens
  that trigger them, so an approval step or an API route can call the same
  function.
- **Evidence to search for:** an approvals table or state; API routes with
  key checks; action code tangled into screen code (a sign there is no seam).

### 20. Outside promises

- **Pack:** Any. **Default:** the list of legal documents is a seam;
  certification, a pen test and uptime promises are not needed yet.
- **Built looks like:** terms, a privacy notice and a data-processing
  agreement exist before the first outside user. Later: a certificate, a pen
  test report, a written uptime promise.
- **An acceptable seam (legal documents):** a short list in the repo of the
  documents that must exist before the first outside user, with an owner.
- **Evidence to search for:** a legal or compliance folder or list; links to
  terms and privacy pages; any promise made in the README.

## The readiness file

One file, `READINESS.md`, in the repo root. It records what the code alone
cannot show: which packs are on, and the mark the owner chose for each layer.
Check mode reads it as the project's stated promises and checks the code
against them. The format is fixed so that other tools can read the same file.

Rules:

1. The first line is `# Readiness`. The second non-blank line is
   `Readiness file format: 1`.
2. A `## Packs` section holds one table with exactly these columns:
   `Pack`, `On or off`, `Why`, `Date`. All five packs are listed, Core first.
   `On or off` holds the word `on` or `off`. Every `off` has a reason in `Why`
   and a date.
3. A `## Layers` section holds one table with exactly these columns:
   `#`, `Layer`, `Mark`, `Second part`, `Reason`, `Date`, `Evidence`. All
   twenty layers are listed, in order, with the names from the table above.
4. `Mark` is one of `built now`, `seam only`, `not needed`. For the five
   two-part layers (13, 14, 17, 18, 20) `Mark` is the mark of the first part
   and `Second part` is the mark of the rest. In layer 14 `Mark` is staging
   and rollback and `Second part` is backup and restore. For every other
   layer `Second part` is `-`. A file written before layer 14 had two parts
   has `-` there: a check reads that as "backup and restore: not recorded"
   and asks the owner.
5. Every `not needed` has a reason and a date. So does every mark that departs
   from the default. A layer whose pack is off is marked `not needed` with the
   reason `pack off`.
6. `Evidence` is a path, with a line number where that helps
   (`app/permissions.py:12`), for every `built now` and `seam only`. It is `-`
   for `not needed`.
7. Dates are written year first: `2025-03-14`.
8. A change to a mark is made by editing its row and its date. The file holds
   the present state, not a history. Git keeps the history.

### A short filled example

A small hosted tool with sign-in, no customer data and no paid services. Only
the first rows of the layer table are shown here; a real file lists all twenty.

```markdown
# Readiness

Readiness file format: 1

## Packs

| Pack | On or off | Why | Date |
|---|---|---|---|
| Core | on | Every project has it. | 2025-03-14 |
| Customer data | off | Stores only the team's own room list. No customer records. | 2025-03-14 |
| Logins and roles | on | Staff sign in; managers can edit, others can only read. | 2025-03-14 |
| Hosted | on | Runs as one shared service. | 2025-03-14 |
| Paid and AI | off | Calls no paid service and no AI model. | 2025-03-14 |

## Layers

| # | Layer | Mark | Second part | Reason | Date | Evidence |
|---|---|---|---|---|---|---|
| 1 | Runs on a clean machine | built now | - | | 2025-03-14 | README.md:8 |
| 2 | Release engineering | built now | - | | 2025-03-14 | .github/workflows/ci.yml:5 |
| 3 | Security basics | built now | - | | 2025-03-14 | .env.example:1 |
| 4 | Settings and switches as data | seam only | - | One settings module, fixed values for now. | 2025-03-14 | app/settings.py:1 |
| 5 | Accessibility basics | built now | - | | 2025-03-14 | docs/standards.md:40 |
| 6 | Tenancy and data isolation | not needed | - | pack off | 2025-03-14 | - |
| 10 | Permissions through one function | built now | - | | 2025-03-14 | app/permissions.py:12 |
| 13 | Observability | built now | seam only | Errors go to one hook that only logs today. | 2025-03-14 | app/logging.py:9 |
| 20 | Outside promises | seam only | not needed | No outside users yet. | 2025-03-14 | docs/legal-list.md:1 |
```
