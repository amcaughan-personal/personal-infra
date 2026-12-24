include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "${get_repo_root()}/infra/aws/terragrunt/modules/member-account"
}

# The organization's settings come first.
dependencies {
  paths = ["../../organization"]
}

inputs = {
  name      = "projects"
  unit_name = "workloads"

  # Set by hand once, because this repo is public.
  email_param_name = "/infra/projects_account_email"
}
