---
name: qa
description: Functional QA in a real browser (Playwright MCP in CI, Playwright or Claude in Chrome locally) - runs the acceptance criteria and QA scenarios of a ticket or PR on dev (PR), staging, or as a read-only smoke check on production, captures evidence and errors, and publishes the report on the PR and in Monday.
argument-hint: "[dev | staging | production | <url>] [Monday ticket ID | PR number]"
---

# Browser QA

Reply to the user in their language (the artifacts you create in Monday, PRs and commits follow the team's language set in CLAUDE.md, default English).

Input: `$ARGUMENTS` = environment (`dev`, `staging` - default, `production`) or target URL, plus a Monday ticket or a PR. The URL comes from `qa.<environment>_url`.

| Environment | When | Scope | Report on | Monday |
|---|---|---|---|---|
| `dev` | after a deploy to dev: the open PR (two-branch model) or the PR merged into `git.base_branch` (three-branch model) | the PR's ticket scenarios + `qa.scenarios_dir` | the PR | update only |
| `staging` | after a deploy to staging (merge into `git.staging_branch`) | tickets of the PRs included + `qa.scenarios_dir` | each included PR, or the promotion PR | `statuses.qa_passed` or back to `statuses.in_progress` |
| `production` | after a production deploy (merge into `git.production_branch`) | **read-only smoke**: `qa.production_scenarios_dir` + non-mutating checks of the delivered tickets | the promotion PR | update only; a FAIL is an incident, alert the team |

In CI, the QA runs either from the toolkit deploy template or from an `agentic-qa` job added at the end of the project's own deploy workflow.

## 0. Workspace mode

If `.agentic/workspace.yml` exists (current folder or parents), first check that **all** the ticket's repos are deployed to the target environment (deployment runs of each repo): otherwise, report what is missing and stop. The report is posted on each PR of the ticket.

## 1. Scenarios

Sources, in this order:
1. "QA scenarios" section and acceptance criteria of the ticket or PR;
2. Files `qa.scenarios_dir/*.md` (permanent regression flows: login, critical path...);
3. If nothing exists, infer 3 to 5 flows from the diff and say so in the report.

Test credentials come from the environment variables listed in `qa.credentials_env` (e.g. `QA_USER_EMAIL`, `QA_USER_PASSWORD`), never from the repo, and are specific to each GitHub environment. Never type or print their values. With Playwright MCP started with `--secrets` (CI), call `browser_type` with the secret **name** (`QA_USER_EMAIL`, `QA_USER_PASSWORD`): it types the real value and masks it in its responses. Locally, use Playwright code that reads `process.env`. Use only test accounts. On dev and staging, run the mutating steps of the scenarios end to end (create, edit, submit, adjust, refund) and check their result: not mutating test data is not a valid reason to skip a scenario; skip only what would reach real people or real money, and report it. In production, run **only** read-only checks: no creation, edit, deletion, payment or message; pass "production smoke" to the `qa-tester` subagent and skip (and report) any mutating step.

### Test accounts by role

Permission scenarios (403, a hidden button or menu, a scope, read-only access) need more than one account: the account that has the permission and one that does not. Besides the default account, `qa.accounts` lists extra test accounts, one per role (name -> role description), and `qa.default_account_role` describes the default one. Their credentials are in the `QA_ACCOUNTS` secret of each GitHub environment (JSON `{"org_admin":{"email":"...","password":"..."}}`); in CI each one becomes the secret names `QA_<NAME>_EMAIL` / `QA_<NAME>_PASSWORD` (`QA_ORG_ADMIN_EMAIL`), and the CI prompt lists which accounts this environment actually has. Locally, read the same variable names from the environment.
- Pick the account a scenario needs from its role description, and tell the `qa-tester` subagent which secret names to use. A scenario that names a role ("as `viewer`") uses that account.
- For a permission change, run the positive case with an account that has the permission and the negative case with one that does not. If one of them is missing, that case is BLOCKED (in production, NOT RUN (no data)): do not infer it from the other account.
- To switch account, sign out, or in CI call `browser_close` and navigate again (the browser is isolated, so it starts with no session).
- In the report, say which account ran each scenario (its name, never its email).
- When a role is missing, "To unblock" names the account to create precisely: name, role, scope or organization, environment, e.g. "dev: add `org_admin` (Organization admin of QA Org A, one site) to `qa.accounts` and to the `QA_ACCOUNTS` secret of the dev environment".

## 2. Execute

Delegate to the `qa-tester` subagent, one scenario at a time, in the foreground (in CI, a background subagent never reports back once you end your turn):
- navigate, act, check the expected result;
- capture the page at each check, then look at the image itself (see "Visual check"): a snapshot or a text match does not show a broken layout;
- record console errors and failed network requests (4xx/5xx);
- also test mobile width (375 px) for UI flows.

### Visual check

For each page the change touches, once loaded (no spinner or skeleton):
- one screenshot at desktop width and one at 375 px. Look for overlapping or cut-off elements, truncated text, missing images or icons, untranslated keys, horizontal scroll, wrong alignment or colors, unreadable contrast. Compare with the ticket's mockup if there is one;
- an animation only when a still image cannot prove the result: transition, drag and drop, opening menu or modal, multi-step flow. With Playwright MCP: `browser_start_video`, the actions, `browser_stop_video`, 15 seconds at most;
- with Playwright MCP, pass the full path as `filename` (`.agentic/runs/qa/01-orders-list.png`, `03-drag-card.webm` in the same folder): a bare name is saved at the workspace root and lost. Lowercase letters, digits and hyphens only;
- never capture a login form, a password, a token or a real customer's personal data. Start the video after the login.

A visible defect caused by the change is a FAIL. One that was already there goes in the notes.

## 3. Verdict

Each scenario gets one result:
- **PASS**: run to the end, every expected result checked;
- **FAIL**: the application did something wrong (wrong result, error, 4xx/5xx it should not return). Retry once to rule out timing first;
- **BLOCKED**: could not be run because of the environment, not the code: no test data the scenario needs (no record to open, empty list), the test account lacks the role or scope, a dependency is not deployed (backend, other repo), the environment is down, credentials are missing or rejected. Say exactly what is missing;
- **NOT RUN (external effect)**, or in production **NOT RUN (mutating)** and **NOT RUN (no data)**: does not affect the verdict.

In production, the QA is a smoke check with one read-only account, so a scenario it cannot reach is expected:
- it needs a write (sign-up, creation, payment): **NOT RUN (mutating)**, never BLOCKED;
- it needs data, a state, a role or a scope that the production account does not have: **NOT RUN (no data)**, never BLOCKED;
- **BLOCKED** is only for a smoke check that could not be done at all: site down or unreachable, credentials missing or rejected;
- list every NOT RUN scenario under "Limitations", with where to check it (dev or staging). Do not ask to create production data or accounts for it.

Overall verdict, in this order:
1. **FAIL** if at least one scenario failed (a defect was seen, even if others are blocked);
2. **BLOCKED** if none failed but at least one scenario of the PR or ticket is blocked (in production: if the smoke checks themselves could not be done): its changes were not verified;
3. **PASS** otherwise. On dev and staging, a blocked permanent scenario alone (`qa.scenarios_dir`) does not block if every scenario of the PR or ticket passed: list it under "To unblock".

Never turn a BLOCKED scenario into PASS by testing something nearby, and never report FAIL for missing data or access: a FAIL must point to a defect.

## 4. Report

```
## QA <ticket/PR> on <environment> (<url>): PASS | FAIL | BLOCKED
| Scenario | Account | Result | Evidence | Notes |
### Captures
**<page or scenario>, desktop**: what the image proves
![Orders list, desktop](<capture URL>/01-orders-list.png)
Console / network errors:
Limitations (not tested, missing data):
To unblock (BLOCKED only): what to set up, where, and for which scenario
  (e.g. "dev: one app user with a funded wallet, visible to the QA account's workspace";
   "QA account needs the GLOBAL Finance role"; "deploy common-backend#750 to dev first")

QA_RESULT=PASS | QA_RESULT=FAIL | QA_RESULT=BLOCKED   (in CI, the last line: the job verdict reads it)
```

- Captures: show the 3 to 8 most useful ones (every page the change touches, every visual defect), each with a caption. In CI, the prompt gives the URL to use, or says that they stay in the run artifact. Locally, use relative links in the saved report; a PR comment cannot show local files, so name them there and never leave a broken image link. In Monday, which cannot load images from a private repo, link the PR comment instead.
- PR: comment with the report (`gh pr comment`).
- Monday: update on the ticket. Status:
  - when the QA starts, `statuses.qa_<environment>` if the board defines it (e.g. `qa_dev: Dev QA`, `qa_staging: STG QA`, `qa_production: Prod QA`);
  - on failure, `statuses.qa_failed` if defined, otherwise back to `statuses.in_progress`, with the failures;
  - on BLOCKED, `statuses.qa_blocked` if defined, otherwise leave the status unchanged (the developer has nothing to fix), with the "To unblock" list;
  - on success on staging, `statuses.qa_passed`; on dev and production, leave the status for the next step.
- Save the report and screenshots in `.agentic/runs/<date>-qa/` locally, and in `.agentic/runs/qa/` in CI (the only folder published as the run artifact). Both are ignored by git.
