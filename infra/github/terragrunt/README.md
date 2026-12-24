# GitHub Control Plane

This subtree manages GitHub as infrastructure for the `amcaughan-personal` org: every
repository's settings, rules and environments. The AWS account lives alongside it in
[`infra/aws/terragrunt`](../../aws/terragrunt).

## Structure

- `config/repositories.yaml`: every managed repository and what it gets (rulesets,
  required checks, a production environment). Adding a repo means adding an entry here.
- `modules/repositories/`: everything managed about each repository, for each entry
- `live/repositories/`: applies it (one stack, one state, one plan for the whole org)

## Authentication

AWS credentials are all you need: state is in the shared S3 bucket, and the GitHub
credentials come from SSM.

- **The GitHub App** `amcaughan-personal-terraform` is installed on the org (all
  repositories) with Administration, Environments, Issues (for labels) and Variables read and
  write. It issues hour-long tokens, never expires as a whole, and isn't tied to a person.
- **Its private key** lives in the SecureString `/personal-infra/github-app-private-key`,
  made by hand with the command below. Terraform doesn't manage it, because that would copy the
  key into state: `ignore_changes` leaves the value alone, but each apply still reads it. Its
  App and installation IDs are in `root.hcl`.
- `root.hcl` reads the key at run time and passes it to Terraform as an environment variable,
  so it never appears in generated files, state or output.
- **To replace the key** (if it may have leaked): on the App's settings page, generate a new
  private key, store it, then delete the old key there:

  ```bash
  aws ssm put-parameter --region us-east-2 --name /personal-infra/github-app-private-key \
    --type SecureString --overwrite --value "file://<new-key>.pem" && rm <new-key>.pem
  ```

## What each repository gets

Per entry in `config/repositories.yaml` (set only what differs from the defaults):

- **The repository itself.** Terraform never deletes one: destroy is blocked, and removing an
  entry would archive the repo. Org standard, set as module defaults:
  - squash or rebase merges only; branches deleted after merging
  - issues on; wiki and projects off (docs live in each repo)
  - vulnerability alerts, secret scanning and push protection on (free for public repos)
  - private, unless `visibility: public`. GitHub's Free plan gives private repos no
    rulesets, secret scanning or push protection, so they go without, and `pages`,
    `releases`, `required_checks` and `environments` are rejected
  - description, homepage and topics per repo; GitHub Pages left to each repo's workflow
- **Protected Main** (public repos, on unless `protected_main: false`)
  - every change goes through a PR (no approval needed in a solo org); threads resolved
  - the repo's `required_checks` must pass, reported by GitHub Actions
  - linear history; no force pushes or branch deletion
  - admins can bypass, but only through a PR
- **Deployment environments** (e.g. `environments: { staging: {}, production: { approval: true } }`)
  - deploy only from `main`
  - with `approval: true`, a reviewer from `deploy_reviewers` must approve each deploy;
    admins can't bypass (set `approval: false` for pure CI/CD; main-only still applies)
  - a repo's AWS deploy role for an environment trusts only jobs in it (OIDC subject
    `repo:amcaughan-personal/<repo>:environment:<name>`), so neither rule can be skipped by
    editing a workflow

- **Its AWS account ID**, as the secret `AWS_ACCOUNT_ID`, for repos with `aws_accounts`. CI role names
  follow from the repo name, so workflows spell out the role they use.
- **Environment variables published by other repos**: an SSM parameter at
  `/github/<repo>/<environment>/<NAME>` becomes the variable `<NAME>` in that environment,
  for values like URLs (never secrets). A repo publishes them from its own
  Terraform; workflows read `vars.<NAME>`.

## Creating a repository

1. Add an entry, usually starting from the template:

   ```yaml
     my-project:
       description: "What it is"
       template: repo-template
       visibility: public # leave out for a private repo
   ```

2. Plan and apply `live/repositories`. The repo is created with the standard settings (and
   Protected Main if public), and its first commit has the shared security scan.
3. If it's public, add `required_checks` once its workflows have run on a PR (the template's four scans:
   `security / checkov / checkov`, `security / trivy / trivy`, `security / gitleaks / gitleaks`,
   `security / actionlint / actionlint`). Do the same when a repo gains a workflow that runs on every PR.

Without `template`, the repo starts with an empty README so `main` exists.

## Renaming a repository

Its AWS names follow the repo's, so they're replaced, not renamed: destroy the project's own stacks
with the old name first (fine for projects whose data can be pulled again), then:

1. Rename its entry, and its CI roles' folder and names in `infra/aws`.
2. Move everything it has in this stack's state to the new key, so the plan renames it instead of
   making a new repo: `terragrunt state mv` for each `terragrunt state list | grep '"<old>'`.
3. Plan, check that the repo is updated in place, and apply. GitHub redirects the old address.
4. Apply the new CI roles, and destroy the old ones.

## Archiving a repository

Terraform won't delete a repo, and an archived one rejects changes to its settings, so an archived
repo leaves this stack:

1. Remove its entry, and its CI roles from `infra/aws` (destroy those first).
2. Take the repo itself out of the state, so the plan only removes its settings:
   `terragrunt state rm 'github_repository.this["<repo>"]'`. Do the same for
   `github_repository_pages.this["<repo>"]` to keep its site up.
3. Plan, check that only that repo's settings go, and apply.
4. `gh repo archive amcaughan-personal/<repo>`
