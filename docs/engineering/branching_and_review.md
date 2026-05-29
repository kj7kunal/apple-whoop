# Branching And Review Workflow

## Branch Model

```text
main <- develop <- feature-main <- agent branches
```

`feature-main` is the integration base for the validation companion app. Developer agents branch from `feature-main`, open PRs back to `feature-main`, and reviewer agents validate before merge.

## Developer Agent Flow

1. Pick a GitHub issue labeled `agent-ready`.
2. Create a branch from latest `origin/feature-main`.
3. Work only in the issue scope.
4. Run the listed validation command.
5. Open a PR to `feature-main`.
6. Include claim-boundary and data-privacy notes.

## Reviewer Agent Flow

Reviewer agents must inspect the diff and run relevant checks. A PR can merge into `feature-main` only if:

- It targets `feature-main`.
- It links an issue or coordination-board entry.
- Tests pass.
- No raw health data or generated artifacts are committed.
- No forbidden claims from `docs/do_not_claim.md` are introduced.
- Export schemas remain documented and compatible.
- HealthKit permission strings are updated when data types change.

## Promotion Gates

Only the facilitator/human promotes `feature-main -> develop`. `main` receives release PRs only from `develop`.

Before promotion to `develop`:

- Freeze `feature-main`.
- Run Python tests.
- Build iPhone/watch targets locally.
- Run export schema checks.
- Complete the auditable manual matrix with device/OS, build, tester, date, pass/fail, evidence, and blocker status.
- Confirm privacy/claims checklist.
