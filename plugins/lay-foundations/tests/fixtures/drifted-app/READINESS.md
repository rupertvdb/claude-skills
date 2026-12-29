# Readiness

Readiness file format: 1

An invented fixture. This file was right when it was written. It has not been
touched since the customers table was added, which is the drift the check
should report.

## Packs

| Pack | On or off | Why | Date |
|---|---|---|---|
| Core | on | Every project has it. | 2025-03-14 |
| Customer data | off | No customer data. The app only lists the team's own rooms. | 2025-03-14 |
| Logins and roles | off | Nobody signs in. The room list is open to the whole team. | 2025-03-14 |
| Hosted | on | Runs as one shared service for the team. | 2025-03-14 |
| Paid and AI | off | Calls no paid service and no AI model. | 2025-03-14 |

## Layers

| # | Layer | Mark | Second part | Reason | Date | Evidence |
|---|---|---|---|---|---|---|
| 1 | Runs on a clean machine | built now | - | | 2025-03-14 | README.md:9 |
| 2 | Release engineering | built now | - | | 2025-03-14 | .github/workflows/ci.yml:5 |
| 3 | Security basics | built now | - | | 2025-03-14 | .env.example:4 |
| 4 | Settings and switches as data | not needed | - | The app has no tunable values yet. | 2025-03-14 | - |
| 5 | Accessibility basics | not needed | - | No user interface; the app prints a list. | 2025-03-14 | - |
| 6 | Tenancy and data isolation | not needed | - | pack off | 2025-03-14 | - |
| 7 | Data lifecycle | not needed | - | pack off | 2025-03-14 | - |
| 8 | Audit log | not needed | - | pack off | 2025-03-14 | - |
| 9 | Identity | not needed | - | pack off | 2025-03-14 | - |
| 10 | Permissions through one function | not needed | - | pack off | 2025-03-14 | - |
| 11 | SSO and MFA | not needed | - | pack off | 2025-03-14 | - |
| 12 | Admin and support console | not needed | - | pack off | 2025-03-14 | - |
| 13 | Observability | seam only | seam only | One place prints; a logger can replace it there. | 2025-03-14 | app/main.py:10 |
| 14 | Staging and rollback | not needed | - | One team, one copy, no outside users yet. | 2025-03-14 | - |
| 15 | Background jobs | not needed | - | Nothing slow to run. | 2025-03-14 | - |
| 16 | Notifications | not needed | - | The app sends nothing. | 2025-03-14 | - |
| 17 | Metering and billing | not needed | not needed | pack off | 2025-03-14 | - |
| 18 | AI governance | not needed | not needed | pack off | 2025-03-14 | - |
| 19 | Approvals, public API and integrations | not needed | - | No outside users yet. | 2025-03-14 | - |
| 20 | Outside promises | not needed | not needed | No outside users yet. | 2025-03-14 | - |
