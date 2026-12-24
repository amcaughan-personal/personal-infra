include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "${get_repo_root()}/infra/aws/terragrunt/modules/sso-read-only"
}

inputs = {
  name = "ReadOnly"
}
