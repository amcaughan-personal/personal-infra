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

# For this repo's own drift check (.github/workflows/drift.yml). Applies stay by hand.
inputs = {
  repo         = "personal-infra"
  state_prefix = "aws_infra"

  oidc_subject_prefix = "repo:amcaughan-personal@271645414/personal-infra@1113297605"

  # On top of the shared paths: the alert email address, which the alert stacks look up.
  shared_ssm_parameter_paths = ["/infra/*"]
}
