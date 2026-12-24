include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "${get_repo_root()}/infra/aws/terragrunt/modules/organization"
}

inputs = {
  trusted_services = [
    "cloudtrail.amazonaws.com", # one audit log for every account
    "iam.amazonaws.com",        # managing member accounts' root users
    "sso.amazonaws.com",        # signing in (IAM Identity Center)
  ]

  policy_types = ["SERVICE_CONTROL_POLICY"] # guardrails
}
