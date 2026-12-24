# personal-infra

Personal infrastructure managed with Terragrunt and Terraform:
- **AWS**: my personal AWS account, under `infra/aws/terragrunt`
- **GitHub**: the `amcaughan-personal` org's repositories, rulesets and environments, under [`infra/github/terragrunt`](infra/github/terragrunt/README.md)

Both trees share the same S3 state backend, local Docker tooling, and manual apply process.

Tool versions (Terraform, Terragrunt) are set once in [`.tool-versions`](.tool-versions). The dev container, CI's format check and `root.hcl`'s version constraints all read it, so local runs and CI always use the same versions.
The AWS side defines a small, opinionated baseline focused on:
- account-level security visibility
- high-signal alerts
- cost guardrails

This is just for me personally to manage my AWS account.

What’s in here

- Two AWS accounts: `management` holds billing, sign-in and security, and `projects` everything that gets built (repos are moving there one at a time)
- CloudTrail, with an email saying who did what for rare, risky events in any region: root activity, new ways to sign in, wider access, monitoring turned off (`live/management/security/security-alerts.hcl` lists them)
- GuardDuty in every region, with an automated response to EC2 cryptomining: it stops the instance, or terminates a spot node of the cluster
- Account-wide S3 public access block
- Cost controls (Budgets, Cost Anomaly Detection)
- Secure S3 patterns for logs and state
- Terragrunt-based layout for clarity and dependency management
- Every resource tagged with `Repo` and `Stack`, so anything in the console points back to the code that manages it

What’s intentionally not in here

- Automated apply from CI (this core infra repo would need basically full admin, that's too unsafe)
  Changes are applied manually to keep a clear human approval boundary

Usage

This repo is applied manually via Terragrunt. CI is limited to static analysis, security scanning and a monthly read-only drift check of the AWS stacks ([`drift.yml`](.github/workflows/drift.yml), which can also be started by hand).

Work inside the dev container: in VS Code, *Reopen in Container* (`.devcontainer/`). It's the org's base image ([dev-environment](https://github.com/amcaughan-personal/dev-environment): Ubuntu, AWS CLI, [mise](https://mise.jdx.dev)) plus the Terraform and Terragrunt versions from `.tool-versions`, with `~/.aws` mounted. Without VS Code:

```bash
docker build -f .devcontainer/Dockerfile -t personal-infra-dev .
docker run --rm -it -v "$PWD:/workspace" -v "$HOME/.aws:/home/dev/.aws" personal-infra-dev
```

Coding agents use the `ReadOnly` role (stack `identity/read-only-access`), which can plan but not change anything or read secrets, unless a task needs more. It shares the admin profile's SSO session, so one sign-in covers both. In `~/.aws/config`:

```ini
[profile read_only]
sso_session = my_sso
sso_account_id = <account ID>
sso_role_name = ReadOnly
region = us-east-2
```

Set `AWS_PROFILE=read_only` in the agent's environment (for Claude Code, `env` in `~/.claude/settings.json`), and plan with `-lock=false`, since taking the state lock is a write. This prevents accidents; it isn't a boundary, because the agent can still pick another profile.

On a new account, run `scripts/tf-backend-setup.sh <account>` once first (its folder needs an `account.hcl`): it creates the state bucket and the `/infra/alert_email` SSM parameter the alert topics subscribe.

How the org's CI reaches AWS

Project repos plan on pull requests, apply from `main` and check for drift every day. Each step signs in to AWS with GitHub OIDC as a role defined here, so no project can change its own permissions. This repo itself is applied by hand.

```mermaid
flowchart TB
  subgraph pr ["Pull request"]
    direction LR
    change["Change under infra/"] --> plan["terragrunt-plan<br/>plan role, read-only"] --> comment["Plan comment<br/>addresses and types only"]
  end

  subgraph main ["Merge to main"]
    direction LR
    dev["Apply dev<br/>apply role, infra-dev"] --> preview["Prod plan in<br/>the run summary"] --> approval{{"Approval<br/>infra-production"}} --> prod["Apply prod<br/>apply role"]
  end

  subgraph daily ["Every morning"]
    direction LR
    drift["Drift check on main<br/>plan role, read-only"] --> email["Fails and emails if<br/>AWS doesn't match main"]
  end

  pr -- "merge" --> main
  main ~~~ daily
```

A stack whose plan would destroy or replace anything stops the apply; those changes are applied by hand.

| Role | Who can assume it | What it can do |
|---|---|---|
| `github-ci-plan-<repo>` | the repo's pull requests, and jobs on `main` outside any environment (the drift check) | read every resource's configuration (including Lambda environment variables) and the repo's own state; no data contents or hand-set secrets |
| `github-ci-apply-<repo>` | jobs in the repo's `infra-production` environment, which allows only `main` and waits for approval | create and change the repo's own resources, never delete; create IAM roles only with the repo's permissions boundary |
| `github-ci-apply-<repo>-<env>` | jobs in the repo's `infra-<env>` environment (`infra-dev` or `infra-staging`), which allows only `main` | the same, for that environment's resources, state and boundary only |
| `github-ci-<purpose>-<repo>-<env>` | jobs in one GitHub environment of the repo, e.g. `production` for deploys | one job's permissions, e.g. deploy and invoke one Lambda function, or query the dashboard's tables |

Every project repo whose infra CI applies has an apply role (eks-platform has none: its cluster comes and goes through its own lifecycle role); a few resources each project's stack lists (e.g. creating functions from an image, or the API's CloudFront distributions and smoke-test canary) are still created by hand. Code deploys (the deploy roles) run on every merge that changes the code, separately from infrastructure.

Everything this repo creates for one project repo lives under `infra/aws/terragrunt/live/<account>/repos/<repo>/`, in the one account that repo uses, grouped by kind: its CI roles are in `ci-roles/`, one stack per role; the account-wide stacks sit beside it (`identity/`, `security/`, `visibility/`). Each repo gets a read-only plan role (`github-ci-plan-<repo>`, stack `<repo>/ci-roles/plan`) that its pull requests can assume to run Terragrunt plans, as can jobs on main outside any environment (its scheduled drift check). What CI roles can read comes from the `github-ci-read-access` module: every resource's configuration, but not data contents, except that repo's own Terraform state and `/github/<repo>/` SSM parameters plus the shared `/services/` parameters.

A repo whose infra CI applies also gets an apply role (`github-ci-apply-<repo>`, stack `<repo>/ci-roles/apply`). Only jobs in its `infra-production` GitHub environment, which allows only main, can assume it. A repo that also has a dev or staging environment gets a second role for it (stack `<repo>/ci-roles/apply-<env>`), with its own boundary, so a dev apply, which waits for no approval, can't change production. The repo's `ci-roles/apply.hcl` lists what both may do. It reads what the plan role reads, writes the repo's state, and may create and change, but not delete, the repo's own resources (scoped by name prefix, or by the `Repo` tag where ARNs carry no name, listed per repo in the stack). Destroys stay local applies. The repo's IAM roles must carry its permissions boundary (`github-ci-boundary-<repo>`, or `github-ci-boundary-<repo>-<env>`), which caps what they can do, and the role can't change the boundary or any `github-ci-*` role or policy, so a CI apply can't grant itself more. It can't assume other roles either, and changing who can assume an existing role is a local apply.

Roles that EKS pods use (Pod Identity) follow one convention across three repos, so no change is needed here per role:

1. A tenant repo creates them through its apply role, named `<repo>-pod-<name>` and carrying its boundary, each trusting only `pods.eks.amazonaws.com` with its own namespace and service account. It can't pass them to anything (`pass_role_services` is empty).
2. eks-platform's `cluster-lifecycle` role may pass any `*-pod-*` role, to the Pod Identity service only.
3. eks-platform's tenants stack links a tenant's service accounts only to roles named after that tenant.

Since each apply role can create roles only under its own repo's prefix, a repo can't make a `*-pod-*` role for another tenant, and its boundary still caps what its pods can do.

Roles that GitHub deploys assume live here too once a repo's infra is CI-applied, since CI must not be able to change who can assume what. `github-ci-lambda-deploy-role` (stacks `<repo>/ci-roles/deploy-<environment>`) may update one Lambda function's code and invoke it, only from that GitHub environment; it publishes the environment's `DEPLOY_ROLE_ARN` and `FUNCTION_NAME`. `github-ci-environment-role` is the general form: a role one GitHub environment's jobs assume for one job (`purpose`), with the permissions listed in its stack, publishing its ARN and any values the workflow reads (data-simulator-analytics' deploy and dashboard roles).

Role ARNs are published to SSM at `/github/<repo>/PLAN_ROLE_ARN`, `APPLY_ROLE_ARN` and `APPLY_ROLE_ARN_<ENV>`, and the GitHub stack turns each into that repo's Actions secret of the same name. It reads both accounts, and gives each repo the values from its own (`aws_accounts` in `repositories.yaml`). Any published value that contains an AWS account ID (role ARNs, ECR URLs) becomes a secret rather than a variable, so GitHub masks it in public workflow logs.

The roles trust GitHub's immutable OIDC subject (`repo:<org>@<org id>/<repo>@<repo id>:...`), so a repo deleted and recreated under the same name doesn't match. The org is opted in to that format with one API call, because the GitHub Terraform provider can't manage it. GitHub requires claim keys with it; `repo` and `context` match its default subject:

```bash
# needs the admin:org scope: gh auth refresh -h github.com -s admin:org
echo '{"use_immutable_subject":true,"include_claim_keys":["repo","context"]}' \
  | gh api -X PUT orgs/amcaughan-personal/actions/oidc/customization/sub --input -
gh api repos/amcaughan-personal/<repo>/actions/oidc/customization/sub --jq .sub_claim_prefix  # check a repo
```

If you copy pieces from this repo, do so deliberately. Most modules are tightly scoped to a single-account context.

License

MIT
