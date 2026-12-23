# Installation

[Français](fr/installation.md)

## 1. Install the Claude Code plugin (once per machine)

```bash
claude plugin marketplace add christophe77/agentic-delivery-pipeline
claude plugin install agentic@agentic-delivery
```

To work on the toolkit itself, load it from a local folder instead:

```bash
claude --plugin-dir /path/to/agentic-delivery-pipeline
```

Monday.com: the Claude Monday connector (OAuth) is enough locally. Playwright MCP ships with the plugin.

## 2. Wire a project

Type `/agentic:pipeline-init <Monday board link or ID>` in a Claude Code session (not in a shell), opened:
- **in the project repo** (repo mode): the skill writes `.agentic/pipeline.yml`, copies the caller workflows to `.github/workflows/` and adds a `CLAUDE.md` section;
- **in a folder that contains several repos** of one product (workspace mode): it also writes `.agentic/workspace.yml` and a root `CLAUDE.md`, then wires each repo. See [workspace.md](workspace.md).

The board can be given as a link (`https://<your-space>.monday.com/boards/1234567890`) or as its ID (`1234567890`).

## 3. GitHub secrets and variables (per repo or per organization)

You type the values yourself: they are prompted for, so they never land in the repo or in your shell history.

| Name | Type | Used by | Required |
|---|---|---|---|
| `ANTHROPIC_API_KEY` or `CLAUDE_CODE_OAUTH_TOKEN` | secret | review, QA | yes |
| `MONDAY_API_TOKEN` | secret | QA (ticket updates from CI) | no |
| `QA_USER_EMAIL`, `QA_USER_PASSWORD` | secrets of each environment (`dev`, `staging`, `production`), one test account per environment | QA | if the app has a login |
| `QA_ACCOUNTS` | secret of each environment: extra test accounts, one per role, as JSON (see below) | QA (permission scenarios) | no |
| `AWS_ROLE_ARN` | environment **variable** (`dev`, `staging`, `production`) | deploy | for AWS targets |
| `CONTEXT_REPOS_TOKEN` | secret | CI review in workspace mode (clones private sibling repos) | if `context-repos` is used |

`CONTEXT_REPOS_TOKEN`: a fine-grained token limited to the sibling repos, with **Contents: read-only** permission only, and an expiry date.

```bash
gh secret set ANTHROPIC_API_KEY
gh secret set MONDAY_API_TOKEN
gh secret set QA_USER_EMAIL --env staging
gh secret set QA_USER_PASSWORD --env staging
# same for --env dev and --env production (a dedicated read-only test account in production)
```

### Test accounts by role

With a single test account, every scenario that checks a permission ends BLOCKED: the account lacks the role the change targets, or the negative case (a user without the permission) cannot be run. Give the QA one account per role:

1. Describe the roles in `.agentic/pipeline.yml` (no secrets there):

   ```yaml
   qa:
     default_account_role: Staff, Finance role, GLOBAL scope   # role of QA_USER_EMAIL
     accounts:
       org_admin: Organization admin of "QA Org A" (ORGANIZATION scope, one site), not staff
       viewer: Read-only role, no write permission (e.g. no loyalty.update)
   ```

2. Store their credentials in one JSON secret per environment. It can hold fewer accounts than `qa.accounts` (for instance none in production): the QA reports the missing ones under "To unblock".

   ```bash
   gh secret set QA_ACCOUNTS --env dev
   # value: {"org_admin":{"email":"...","password":"..."},"viewer":{"email":"...","password":"..."}}
   ```

   Names use letters, digits and `_` (`user` is reserved for the default account). In CI, `org_admin` becomes the secret names `QA_ORG_ADMIN_EMAIL` / `QA_ORG_ADMIN_PASSWORD`, typed by Playwright MCP, so Claude never sees the values. Locally, export the same variables.

3. Pass the secret from the caller workflows: `QA_ACCOUNTS: ${{ secrets.QA_ACCOUNTS }}` next to `QA_USER_PASSWORD` (in the templates since 0.3.14).

In tickets, a scenario that depends on a role names its account ("As `viewer`: the Adjust button is hidden").

In an organization, prefer organization secrets limited to the relevant repos:
`gh secret set ANTHROPIC_API_KEY --org my-org --repos "repo-a,repo-b"`.

## 4. GitHub environments

```bash
gh api -X PUT repos/<owner>/<repo>/environments/dev
gh api -X PUT repos/<owner>/<repo>/environments/staging
gh api -X PUT repos/<owner>/<repo>/environments/production
```

Then in Settings > Environments:
- `dev`: deployed from pull requests, so any branch; give it its own AWS role and data, never shared with staging or production;
- `staging`: limit **Deployment branches** to `staging`;
- `production`: set **Required reviewers** and limit **Deployment branches** to `main`. This is the human gate before production.

## 4 bis. Branches

```
feature/* ──PR──▶ staging ──promotion PR──▶ main
           review + QA dev     QA staging        approval + QA prod
```

- Create `staging` from `main` if it does not exist, and set it as the default branch so PRs target it.
- Protect `staging` and `main`: pull request required, required checks green (review, CI, `qa-dev` on `staging`).
- Merge promotion PRs with a merge commit (not a squash) so both branches stay aligned.
- Write a few read-only scenarios in `.agentic/qa/production/` (pages load, login, key data visible): they are the only ones run in production.
- No `dev` environment? Remove the `ci`, `dev` and `qa-dev` jobs from `agentic-review.yml`.
- `agentic-review.yml` runs on every push to the PR and also when its base branch changes, for example when GitHub retargets a stacked PR after its parent branch is merged (`edited` event). Editing the title or description does not start a review.
- To change `agentic-review.yml`, open the PR against the **default branch**, then merge the default branch into the other long-lived branches the same day. claude-code-action only runs when the calling workflow is identical on the default branch: while they differ, every PR gets a "Claude review skipped" warning and no review (input `mismatch-fails: true` turns it into a failure).

### Three branches (develop / staging / main)

```
feature/* ──PR──▶ develop ──promotion PR──▶ staging ──promotion PR──▶ main
           review     deploy + QA dev     deploy + QA staging    deploy + QA prod
```

In `pipeline.yml`: `git.base_branch: develop`, `git.staging_branch: staging`, `git.production_branch: main`. Promotions: `/agentic:release prepare staging` then `/agentic:release prepare production`. In `agentic-review.yml`, set `branches: [develop]` and keep only the `review` job.

### Keeping your own deploy workflow

If the project already deploys with its own workflow (for example "on PR merged into develop / staging / main"), keep it and do not copy `agentic-deploy.yml`. Add `templates/workflows/qa-after-deploy.yml` as `.github/workflows/agentic-qa.yml`. It is triggered by `workflow_run` when your deploy workflow completes, finds the merged PR, and runs QA in the matching mode (dev, staging, read-only production). Set `workflows:` to the `name:` of your deploy workflow, and map the branches to the GitHub environment names (e.g. `development`).

Why a separate workflow: claude-code-action only runs when the workflow file that calls it is identical on the default branch. A QA job inside the deploy workflow is skipped as soon as someone changes that workflow on `develop` (a new build variable, for example). A `workflow_run` workflow always runs from the default branch, so it is not affected. Merge it on the default branch first. The older snippet `agentic-qa-job.yml`, which is appended to the deploy workflow, still works, but under that constraint.

### Screenshots and animations in the QA report

On dev and staging, the report can show the tested pages inline (desktop, 375 px, and a GIF when a transition or a multi-step flow matters). In the job that calls `qa.yml` (already in the templates since 0.3.15):

```yaml
permissions:
  contents: write              # instead of read
with:
  publish-screenshots: true
```

- GitHub has no API to attach an image to a comment, so a separate `evidence` job pushes the captures named in the report to the `agentic-qa-evidence` branch (input `evidence-branch`). The job that runs Claude keeps a read-only token.
- The branch holds a single commit, rewritten at each run, and drops captures older than 30 days (`evidence-retention-days`): older reports then show broken images. No ruleset may block force pushes on it, and a host that builds every branch should ignore it.
- Anyone who can read the repo sees the captures, everyone if it is public. Use test data only on dev and staging. Production captures are never pushed: they stay in the run artifact.
- Without these two lines, nothing changes: the captures are in the run artifact only.

### Exploratory QA (optional)

The QA of a PR checks what someone wrote down. The exploratory pass looks for the rest (refused names, broken Back button, draft text, console errors), judged against the tickets, the docs and the code. To enable it, copy `templates/workflows/qa-explore.yml` to `.github/workflows/agentic-qa-explore.yml` **on the default branch**, then set the schedule, the environment and the branch deployed on it.

- It runs weekly, or from the "Run workflow" button, where you can give an area to look at first. Locally: `/agentic:qa explore dev`.
- The report is a comment on one issue, "Exploratory QA (dev)": defects (new, known, fixed), points to decide, areas covered, and scenarios worth making permanent. Nothing on PRs, nothing in Monday: you decide what becomes a ticket.
- A defect gives a warning, not a failed job. The job fails only if the pass could not run (site down, login rejected).
- Dev or staging only: it fills in forms and creates records named `QA-EXPLORE...`, which can stay behind. Use a dedicated test account, never a person's, and schedule it when the environment is up.
- Each run uses Claude tokens, up to `max-turns` (150 in the template, against 120 for a PR QA).

## 5. AWS (OIDC, no access keys)

1. Create the deploy policy from `infra/aws/ecs-deploy-policy.json` (replace REGION, ACCOUNT_ID, REPOSITORY and role names):
   ```bash
   aws iam create-policy --policy-name gh-deploy-my-repo --policy-document file://ecs-deploy-policy.json
   ```
2. Deploy the role, one stack per environment (`CreateOidcProvider=true` only for the first stack in the account):
   ```bash
   aws cloudformation deploy --template-file infra/aws/github-oidc-role.yml --stack-name gh-oidc-my-repo-staging --capabilities CAPABILITY_NAMED_IAM --parameter-overrides GitHubOwner=my-org GitHubRepo=my-repo Environment=staging CreateOidcProvider=true PolicyArns=arn:aws:iam::<account>:policy/gh-deploy-my-repo
   ```
3. Read the role ARN from the stack outputs and set the variable:
   ```bash
   gh variable set AWS_ROLE_ARN --env staging --body "arn:aws:iam::<account>:role/gh-my-repo-staging"
   ```

Ideally, dev/staging and production live in separate AWS accounts. The `dev` role can be assumed by any pull request of the repo: give it access to the dev resources only.

## Versioning

Projects reference the reusable workflows with `@v1`. Compatible changes move the `v1` tag; breaking changes get `v2`. For sensitive projects, pin a commit SHA instead of a tag.

To call the workflows from repos in other accounts or organizations, the toolkit repo must be public (it contains no secrets by design). If you fork it, publish your fork the same way.

## To validate on the first run

These items depend on tool versions and have not yet run in real conditions:

- [ ] `claude-code-action@v1`: plugin loading through `--plugin-dir`; the review is published by `scripts/post-review.mjs` (one review, inline comments).
- [ ] Resolution of `${MONDAY_API_TOKEN}` in the `--mcp-config` file generated by `qa.yml`.
- [ ] Browser installation for `@playwright/mcp` in CI (aligned Playwright version).
- [ ] Environment-level `vars.AWS_ROLE_ARN` read from a reusable workflow owned by another account.
- [ ] Windows runner: `deploy.build` commands in bash (Git Bash) calling PowerShell.
- [x] Guard hook `scripts/guard.mjs` on Windows (backslash paths): tested.
