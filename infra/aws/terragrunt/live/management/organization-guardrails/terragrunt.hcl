include "root" {
  path = find_in_parent_folders("root.hcl")
}

# The organization must allow policies first.
dependencies {
  paths = ["../organization"]
}

dependency "projects" {
  config_path = "../accounts/projects"

  mock_outputs = {
    unit_id = "ou-0000-00000000"
  }
  mock_outputs_allowed_terraform_commands = ["init", "plan", "validate"]
}

terraform {
  source = "${get_repo_root()}/infra/aws/terragrunt/modules/guardrails"
}

inputs = {
  name    = "keep-monitoring-on"
  unit_id = dependency.projects.outputs.unit_id

  exempt_principals = [
    "arn:aws:iam::*:role/aws-reserved/sso.amazonaws.com/*/AWSReservedSSO_AdministratorAccess_*",
    "arn:aws:iam::*:role/OrganizationAccountAccessRole", # the way in from management if sign-in breaks
  ]
}
