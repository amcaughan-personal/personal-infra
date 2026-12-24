include "root" {
  path = find_in_parent_folders("root.hcl")
}

include "common" {
  path           = find_in_parent_folders("common.hcl")
  merge_strategy = "deep"
}

# The double slash copies all of modules/, which the role module's read-access module needs.
terraform {
  source = "${get_repo_root()}/infra/aws/terragrunt//modules/github-ci-plan-role"
}

# For this repo's own drift check of this account (.github/workflows/drift.yml). Applies stay by hand.
inputs = {
  repo         = "personal-infra"
  state_prefix = "aws_infra"

  # This repo has a plan role in each account, so this one's secret needs a name of its own.
  role_arn_name = "PLAN_ROLE_ARN_PROJECTS"

  oidc_subject_prefix = "repo:amcaughan-personal@271645414/personal-infra@1113297605"

  # On top of the shared paths: the alert email address, which the alert stacks look up, and
  # the role ARNs and names this repo publishes for every other repo's workflows (no secrets).
  shared_ssm_parameter_paths = ["/infra/*", "/github/*"]
}
