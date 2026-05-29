# Agent Coordination Board

This file defines the shared coordination rules for validation companion app work on `feature-main`.
GitHub Issues and PR threads are the live source of truth for current scope, decisions, blockers, review state, and handoff details.

## Branch Rules

- `main`: production only.
- `develop`: accepted integration baseline and default branch.
- `feature-main`: active integration branch for the 14-day validation companion app.
- `agent/<issue-id>-<area>-<slug>`: developer-agent branches from `feature-main`.
- Reviewer agents validate PRs into `feature-main`; facilitator promotes `feature-main` to `develop`.

## Active Work

| Issue | Agent | Branch | Area | Status | Blockers |
| --- | --- | --- | --- | --- | --- |
| bootstrap | Codex facilitator | `feature-main` | SDLC + app scaffold | complete | none |
| worker-d-guardrails | Worker D | `feature-main` | repo/CI/public-data guardrails | in review | none |

## Merge Order

1. Process/infra and templates.
2. Shared data contracts and export schema.
3. iOS shell, labels, notifications, export.
4. watchOS workout controls.
5. HealthKit ingestion and reconciliation.
6. QA/privacy/release hardening.

## Handoff Template

```text
Agent:
Branch:
Base SHA:
Scope:
Files touched:
Validation run:
Known risks:
Conflict notes:
Next handoff:
```

## Non-Negotiables

- No raw Apple Health exports in git.
- No direct commits to `develop` or `main`.
- No silent workout auto-start.
- No forbidden claims from `docs/do_not_claim.md`.
- Calibration workouts must be distinguishable from normal workouts.
