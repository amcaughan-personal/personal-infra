include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "${get_repo_root()}/infra/aws/terragrunt/modules/sso-account-access"
}

dependencies {
  paths = ["../../accounts/projects", "../read-only-access"]
}

inputs = {
  account_name    = "projects"
  permission_sets = ["AdministratorAccess", "ReadOnly"]
}
