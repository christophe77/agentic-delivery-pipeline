# Changelog

All notable changes to this project are documented here. Versions follow [Semantic Versioning](https://semver.org/).

## [0.3.18] - 2026-12-23

### Fixed
- QA jobs no longer fail after a PASS because of the turn limit. claude-code-action marks its step as failed when a run ends above `max-turns`, even when the report is complete. Seen on kadeya-portal #719, #720 and #722 (64, 76 and 88 turns) and common-backend #829 (73 turns), all with a PASS report. Testing one account per role (0.3.14) takes more turns. The default `max-turns` of `qa.yml` goes from 60 to 120; the 45-minute job timeout is unchanged.
- No change needed in caller workflows: picked up through `@v1` once the tag is moved.

## [0.3.17] - 2026-12-23

### Added
- **Exploratory QA** (optional), on a schedule or on request, on dev or staging. The QA of a PR only checks its scenarios: on user-app, a PR without any got the 7 login steps, while the first name field refused `Jean-Pierre` and the privacy policy still showed a draft notice.
  - `qa.yml`: new inputs `mode` (`scenarios` by default, or `explore`) and `focus`. In `explore` mode, the report goes to one tracking issue, "Exploratory QA (<environment>)", nothing is posted on PRs or in Monday, and a defect is a warning, not a failed job. Production is refused.
  - `qa` skill ("Exploratory pass") and `qa-tester` subagent: 5 to 8 areas per run, different each time. A defect must be reproduced twice, quote the rule it breaks and give its cause in the code; what no rule covers is listed apart, under "To decide". Findings already reported are marked KNOWN. The agent only edits or deletes records it created (`QA-EXPLORE` prefix), sends no invitation and commands no real device.
  - New template `templates/workflows/qa-explore.yml` (weekly, plus a "Run workflow" button with a focus area).
- **Action required** to use it: move the `v1` tag first, then copy the template to the project's default branch (docs/installation.md, "Exploratory QA"). Without it, nothing changes: the QA of PRs, staging and production is the same.

## [0.3.16] - 2026-12-21

### Fixed
- Production QA no longer ends BLOCKED, with a failed job, because of scenarios a read-only smoke check cannot reach. On user-app #310, every smoke check passed, but the job failed because the sign-up flow needs a new account and the QA account has no active streak. In production, a scenario that needs a write is now `NOT RUN (mutating)`, and one that needs missing data, state, role or scope is `NOT RUN (no data)`: both are listed under "Limitations" with where to check them, without effect on the verdict. BLOCKED stays for a smoke check that could not be done at all (site down, credentials missing or rejected). Dev and staging are unchanged.
- No change needed in caller workflows: picked up through `@v1` once the tag is moved.

## [0.3.15] - 2026-12-21

### Added
- **Screenshots and animations inline in the QA report** (dev and staging). They were only in the run's zip artifact, so nobody could check the display from the PR.
  - `qa.yml`: new input `publish-screenshots` (default `false`). A new `evidence` job pushes the captures named in the report to a dedicated branch (`evidence-branch`, default `agentic-qa-evidence`), also when the QA failed. The branch is a single commit, and captures older than `evidence-retention-days` (30) are dropped. Production captures are never pushed. A publishing problem is a warning, never a QA failure.
  - Animations: Playwright MCP starts with `--caps devtools` (video recording), and `scripts/publish-evidence.sh` converts the videos named in the report to GIF. Its tools that wait for a human are disallowed.
  - `qa` skill and `qa-tester` subagent: visual check of each changed page at desktop width and 375 px (overlaps, truncated text, missing images, horizontal scroll...), a visible defect caused by the change is a FAIL, and a "Captures" section in the report.
- **Action required** to use it: in the job that calls `qa.yml`, set `contents: write` and `publish-screenshots: true` (docs/installation.md, "Screenshots and animations in the QA report"), on the default branch first. Without it, the captures stay in the artifact.

### Fixed
- QA captures saved with a bare file name went to the workspace root, outside the run artifact. The prompt, skill and subagent now require the full path.

## [0.3.14] - 2026-12-18

### Added
- **Test accounts by role** for browser QA. On kadeya-portal, about two thirds of the BLOCKED QA runs (Dec 2026) came from the single QA account: a Finance role at GLOBAL scope that gets `/403` on the pages a change targets, and no second account to run the negative case (a user without the permission, an org or site admin).
  - `qa.accounts` in `.agentic/pipeline.yml`: account name -> role description (no secrets). `qa.default_account_role` describes the default `QA_USER_EMAIL` account.
  - New optional secret `QA_ACCOUNTS` per GitHub environment, accepted by `qa.yml`: JSON `{"org_admin":{"email":"...","password":"..."}}`. Each entry is added to the Playwright MCP secrets file as `QA_<NAME>_EMAIL` / `QA_<NAME>_PASSWORD`, and its values are masked in the logs. The prompt gets only the account names, their secret names and roles, the accounts declared but missing on this environment, and how to switch account (`browser_close`, then navigate again).
  - `qa` skill and `qa-tester` subagent: pick the account from the role, run a permission change with an account that has the permission and one that does not, give the account of each scenario in the report (new `Account` column), and name the exact account to create under "To unblock".
  - `tickets` skill: a QA scenario that depends on a role names its account and includes the negative case.
  - Caller templates (`agentic-deploy`, `agentic-qa-job`, `agentic-review`, `qa-after-deploy`) pass `QA_ACCOUNTS`; `pipeline.nestjs.yml` and `pipeline.monorepo.yml` show a commented `qa.accounts` example.
- **Action required** to use it: add `QA_ACCOUNTS: ${{ secrets.QA_ACCOUNTS }}` to the `secrets:` of the project's caller workflows (`secrets: inherit` does not cross accounts), declare `qa.accounts`, then set the secret per environment (docs/installation.md, "Test accounts by role"). Without it, nothing changes.

## [0.3.13] - 2026-12-03

### Fixed
- `claude-review.yml`: when claude-code-action skips the review because the calling workflow differs from the default branch, the job no longer fails with "Claude wrote no valid review (review.json: ENOENT)". The action does not expose its `skipped_due_to_workflow_validation_mismatch` flag as an output, so the old guard on "Post review" never matched (kadeya-portal #672, run 46909593508). The skip is now detected from an empty `execution_file`, as `qa.yml` already does. A new "Review skipped (workflow mismatch)" step writes a warning and a run summary saying why and what to do. "Post review" runs only when Claude actually ran, and still fails if Claude ran but wrote no review.
- New input `mismatch-fails` (default `false`): `true` makes that skip fail the job instead of warning.
- Docs: change `agentic-review.yml` through the default branch first, then merge it into the other long-lived branches the same day.
- No change needed in caller workflows: picked up through `@v1` once the tag is moved.

## [0.3.12] - 2026-12-02

### Fixed
- The Claude review now runs again when a pull request is retargeted. On a product repo (#776), GitHub switched a stacked PR's base to `develop` after its parent branch was merged: the build check ran again (fixed there in #731), but the review did not until someone pushed an empty commit.
  - `agentic-review.yml` template: `edited` added to the `pull_request` types. The `review` and `ci` jobs (and so `dev` and `qa-dev`) run on `edited` only when the base branch changed (`github.event.changes.base`), so a title or description edit never starts a paid review. Such an edit gets its own concurrency group, so it does not cancel a review or deploy in progress.
  - `claude-review.yml`: same base-change condition on the `review` job, for callers that trigger on `edited` without filtering it.
- **Action required**: projects set up with `/agentic:pipeline-init` must re-sync `.github/workflows/agentic-review.yml` from the template (or add `edited` to its types, the job conditions and the concurrency group by hand). Updating the toolkit ref alone is not enough: the trigger lives in the caller workflow.

## [0.3.11] - 2026-11-25

### Added
- QA verdict **BLOCKED**, next to PASS and FAIL: a scenario of the PR or ticket could not be run because of the environment (no test data, test account without the role or scope, dependency not deployed, environment down), not because of a defect. On kadeya-portal #662, every PR scenario was "NOT RUN" because dev had no app user for the QA account, and the job reported FAIL although no defect was seen.
  - `qa` skill and `qa-tester` subagent: per-scenario result PASS / FAIL / BLOCKED. Overall: FAIL if any defect, else BLOCKED if a PR or ticket scenario is blocked, else PASS. The report gets a "To unblock" section listing what to set up.
  - Monday: on BLOCKED, `statuses.qa_blocked` if the board defines it, otherwise the status is left unchanged (nothing for the developer to fix).
  - `qa.yml`: reads `QA_RESULT=BLOCKED` (or BLOCKED in the report title). The job fails by default, with a "QA blocked (not a defect)" annotation, so an unverified change is not taken for a passed QA. New input `blocked-fails: false` makes it a warning. New workflow output `result` (PASS, FAIL, BLOCKED).
  - `release close`: a BLOCKED production QA does not close the release either.

## [0.3.10] - 2026-11-24

### Fixed
- `qa-after-deploy.yml` template: the `resolve` job gets `contents: read`. With `pull-requests: read` alone, reading the PR's `mergeCommit` fails with "Resource not accessible by integration", so the QA never started (kadeya-portal, Agentic QA #2).
- Same template: the header explains that `workflows:` entries are filter patterns. On kadeya-portal, the deploy workflow name contains `+`, so Agentic QA never triggered until it was escaped (`\+`).

## [0.3.9] - 2026-11-23

### Changed
- CI review is published as **one GitHub pull request review**: the summary as its body and the findings as inline comments, so **one notification** per review instead of one per comment. On kadeya-portal #651, a review meant 7 emails. Claude no longer posts on the PR: it writes `.agentic/runs/review.json` (`summary`, `comments` with `path`, `line`, `body`), and `scripts/post-review.mjs` publishes it:
  - comments on diff lines appear inline;
  - findings on lines outside the diff, which GitHub refuses inline, are added to the summary with a link to the line;
  - the review is always `event: COMMENT`, never an approval or a change request.
  Claude loses `gh pr comment` and the inline comment tool, and gets `Write`. The "Post review" step fails when Claude wrote no review, replacing the "Review posted" check.

## [0.3.8] - 2026-11-21

### Fixed
- QA verdict: when the report has no `QA_RESULT=` line, the PASS or FAIL at the end of its title (`## QA ...: PASS`) is used, with a warning. A report with neither fails with an explicit error. On kadeya-portal #650, all scenarios passed and the report title said PASS, but the job failed because the model forgot the last line.
- `qa` skill: the report template ends with the `QA_RESULT=` line.

## [0.3.7] - 2026-11-20

### Added
- `templates/workflows/qa-after-deploy.yml`: browser QA as a standalone workflow triggered by `workflow_run` when the project's own deploy workflow completes. It finds the merged PR (number, base, merge commit) and maps the base branch to the QA mode and GitHub environment. It is now the recommended setup for projects that keep their own deploy workflow (docs and `pipeline-init`). On kadeya-portal, the QA job appended to `deploy-dev.yml` was skipped after #651 added build variables to that file on `develop`: claude-code-action requires the calling workflow file to be identical on the default branch, and a `workflow_run` workflow always runs from there.
- `qa.yml`: `pr-number` and `pr-base` inputs, for callers that are not `pull_request` events.

## [0.3.6] - 2026-11-20

### Fixed
- CI review: sibling context repos were always cloned on their default branch. The branch lookup (`git ls-remote`) ran inside the checkout, where the auth header set by `actions/checkout` (the calling repo's token) overrides the token in the URL, so the lookup always failed. It now runs outside the checkout. On kadeya-portal #650, the backend was read on `main` instead of `develop`, and the review could not check SJ-BE-3.

## [0.3.5] - 2026-11-20

### Fixed
- QA login in CI: the prompt asked to read `process.env` from Playwright MCP code, which has no `process` in its sandbox. On kadeya-portal #649 the QA could not log in and failed. It now types the secret **names** with `browser_type`: Playwright MCP, started with `--secrets`, substitutes the real values and masks them in its responses.
- CI review and QA: subagents run in the foreground (`CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=1` and an explicit instruction). On kadeya-portal #650 and #651, Claude launched the `reviewer` and `security-reviewer` subagents in the background, wrote "waiting for the subagents" and ended its turn: the one-shot session stopped there and nothing was posted, after about $1 of tokens each.
- CI review: sibling context repos are cloned on the PR branch, then on the PR **base** branch (e.g. `develop`), then on the default branch. Before, a backend without the same branch was read on `main`, which missed changes already on `develop`.

## [0.3.4] - 2026-11-20

### Fixed
- CI review: a run could end green without posting anything (kadeya-portal #650 and #651: 13 to 17 turns, no comment). The prompt now states that the run is non-interactive, that a missing ticket or criteria goes in the summary, and that the summary comment is always posted.
- CI review: a "Review posted" step fails the job when Claude posted no comment, instead of a silent green run.
- CI review: the PR's Monday ticket (Monday URL, `Monday #id` or `MON-id` in the description, or an ID in the branch name) is fetched by a shell step before Claude starts, into `.agentic/runs/monday-ticket.md`, and read first. New optional secret `MONDAY_API_TOKEN` for `claude-review.yml`: the token never reaches the agent and no tokens are spent looking for the ticket.
- CI review: Claude's transcript (`execution_file`, hidden by the action) is uploaded as the `claude-review-transcript` artifact, kept 7 days.

## [0.3.3] - 2026-11-20

### Changed
- QA on dev and staging runs the mutating steps of the scenarios end to end (create, edit, submit, adjust, refund) with the test account and the payment provider's test mode, and checks their result. On kadeya-portal PR #647 the dev QA skipped the wallet adjustment and refund submissions to avoid mutating dev data. Only steps that reach real people or real money are skipped, and reported. Production stays read-only.

## [0.3.2] - 2026-11-20

### Changed
- **CI review on Claude Opus 5.5 by default** (`model` input of `claude-review.yml`, `max-turns` 40 → 60). On kadeya-portal PR #647, the review on the action's default model found nothing where a local Opus review found 4 minor issues and 2 security notes. Set `model: claude-sonnet-5-5` in the caller to halve the cost.
- `qa.yml` gets a `model` input (default `claude-sonnet-5-5`, unchanged behavior).
- `review` skill: severity scale (blocker, major, minor, note), minor findings reported instead of dropped by verification, explicit edge-case checklist (timeouts and unknown outcomes, idempotency, stale state, limits, malformed data).
- `reviewer` and `security-reviewer` subagents: `model: inherit`, so they run on the review model.

## [0.3.1] - 2026-11-19

### Fixed
- QA: skipped with a warning (not failed) when the deployed commit has no `.agentic/pipeline.yml`, e.g. on `main` before the first promotion.
- QA: explicit verdict when Claude did not run (claude-code-action workflow validation: the workflow file must be identical on the default branch) or when setup failed, instead of "No QA report".
- QA: Playwright and Monday MCP servers pre-installed and `MCP_TIMEOUT` raised to 120 s, so the Monday server no longer times out at startup.
- QA: screenshots and evidence saved under `.agentic/runs/qa/` in CI, the folder published as the run artifact.
- QA: test credentials passed to Playwright MCP with `--secrets` (masked in its responses); login forms are filled from `process.env`, never typed by the model.
- Guard hook: no false positive on `process.env` (only real `.env` files are blocked) nor on a protected branch name that appears after `git push` in another command of the same line (e.g. `gh pr create --base main`).

## [0.3.0] - 2026-11-19

### Added
- **Three-branch model** `develop` → `staging` → `main` (`git.staging_branch`): `/agentic:release prepare staging` and `prepare production` open the two promotion PRs.
- **QA after an existing deploy workflow**: `templates/workflows/agentic-qa-job.yml`, a job to append to the project's own deploy workflow; `qa.yml` gets `github-environment` (e.g. `development`) and `commit` inputs.
- Guard hook also blocks direct pushes to `develop`.

### Changed
- **Branch model staging -> main**: feature PRs target `staging` (push deploys to staging), `main` is fed by a promotion PR opened by `/agentic:release prepare` (push deploys to production after approval).
- Guard hook also blocks direct pushes to `staging`.

### Added
- **QA on dev for every pull request**: the review workflow deploys the PR to a `dev` environment and runs browser QA there, in parallel with the AI review.
- **Production smoke QA** after each production deploy: read-only scenarios from `qa.production_scenarios_dir`; `/agentic:release close` waits for it to be green.
- `environment` input on the QA workflow; `qa.dev_url`, `qa.production_url`, `git.production_branch` in `pipeline.yml`; `dev` accepted by the deploy workflow and the OIDC role template.

## [0.2.0] - 2026-11-10

### Added
- **Workspace mode**: work full-stack across several repos of one product from a single Claude Code session (`.agentic/workspace.yml`), with cross-repo contracts, delivery order, same-branch linked pull requests and coordinated releases.
- `context-repos` input and `CONTEXT_REPOS_TOKEN` secret in the review workflow, to clone sibling repos read-only during CI review.
- C++ (CMake, vcpkg) detection in `pipeline-init`; existing release workflows are kept as is.
- English documentation (French kept in `README.fr.md` and `docs/fr/`), FAQ, `llms.txt`, `SECURITY.md`, `CITATION.cff`.

### Changed
- Skills, subagents, workflows and templates are now written in English; skills reply in the user's language.

## [0.1.0] - 2026-11-10

### Added
- Claude Code plugin with skills `pipeline-init`, `epic`, `tickets`, `implement`, `review`, `qa`, `release` and subagents `planner`, `reviewer`, `security-reviewer`, `qa-tester`.
- PreToolUse guard hook blocking secret access, credential writes, environment dumps, pushes to `main`, force pushes and manual production deploys.
- Reusable GitHub Actions workflows: CI matrix per package, gitleaks secret scan, Claude review, Playwright browser QA, deploy (AWS ECS, GitHub Releases, custom command) with OIDC.
- Templates for NestJS, .NET and monorepo projects, caller workflows, `CLAUDE.md` section and QA scenario.
- CloudFormation template for the GitHub OIDC role and a minimal ECS deploy policy.
