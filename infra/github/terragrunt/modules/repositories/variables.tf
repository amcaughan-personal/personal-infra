variable "repositories" {
  description = "Managed repositories, from config/repositories.yaml."

  type = map(object({
    # "private" or "public". On GitHub's Free plan a private repo gets no Protected Main,
    # secret scanning or push protection, and can't use the settings rejected below.
    visibility      = optional(string, "private")
    protected_main  = optional(bool, true)       # PRs required on main (the Protected Main ruleset)
    required_checks = optional(list(string), []) # must pass before merging to main
    # A PR must also include the latest main before merging. Turn off where PRs rarely affect
    # each other, such as blog posts, so merging one doesn't hold up the rest.
    require_up_to_date = optional(bool, true)
    # Versioned with automatic tags: every merge to main is tagged v<major>.<minor>.<patch>
    # (by the repo's own workflow). Adds the release labels that choose a bigger bump, and
    # protects v* tags from being moved or deleted.
    releases = optional(bool, false)
    # The AWS accounts this repo's CI signs in to: it gets their IDs and the values published for
    # it there (see main.tf). One, so a repo never mixes two accounts' values; only
    # personal-infra has roles in both.
    aws_accounts = optional(list(string), [])
    # Deployment environments, e.g. { staging = {}, production = { approval = true } }.
    # All deploy only from main; approval = true also needs a reviewer to approve.
    environments = optional(map(object({
      approval = optional(bool, false)
    })), {})

    pages = optional(bool, false) # publish GitHub Pages, built by the repo's own workflow

    template     = optional(string)      # create from this template repo in the org (new repos only)
    is_template  = optional(bool, false) # this repo is a template others can be created from
    description  = optional(string, "")
    homepage_url = optional(string, "")
    topics       = optional(list(string), [])

    # Settings: the defaults are the org standard; override only with a reason.
    has_issues                      = optional(bool, true)
    has_projects                    = optional(bool, false)
    has_wiki                        = optional(bool, false) # docs live in each repo
    allow_merge_commit              = optional(bool, false) # squash or rebase keeps history linear
    delete_branch_on_merge          = optional(bool, true)
    vulnerability_alerts            = optional(bool, true)
    dependabot_security_updates     = optional(bool, true) # PRs that fix alerted dependencies; needs vulnerability_alerts
    actions_sha_pinning_required    = optional(bool, true) # workflows may only use actions pinned to a full commit SHA
    secret_scanning                 = optional(bool, true) # free for public repos
    secret_scanning_push_protection = optional(bool, true)
  }))

  validation {
    condition     = alltrue([for repo in var.repositories : contains(["public", "private"], repo.visibility)])
    error_message = "visibility must be \"public\" or \"private\"."
  }

  validation {
    condition     = alltrue(flatten([for repo in var.repositories : [for a in repo.aws_accounts : contains(["management", "projects"], a)]]))
    error_message = "aws_accounts can list \"management\" and \"projects\"."
  }

  # Fail here rather than halfway through an apply, or by silently dropping a protection.
  validation {
    condition = alltrue([
      for repo in var.repositories :
      !repo.pages && !repo.releases && length(repo.required_checks) == 0 && length(repo.environments) == 0
      if repo.visibility == "private"
    ])
    error_message = "Private repos can't set pages, releases, required_checks or environments: GitHub's Free plan only supports them on public repos."
  }
}

variable "deploy_reviewers" {
  description = "GitHub users who approve deploys to environments with approval = true."
  type        = list(string)
}
