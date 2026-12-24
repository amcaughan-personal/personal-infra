include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "${get_repo_root()}/infra/aws/terragrunt/modules/organization"
}

inputs = {
  trusted_services = [
    "iam.amazonaws.com", # managing member accounts' root users
    "sso.amazonaws.com", # signing in (IAM Identity Center)
  ]
}
