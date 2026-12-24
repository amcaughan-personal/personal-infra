# Tool versions are set once, in the repo's .tool-versions (also read by the dev image and
# CI). Running with any other version stops here instead of drifting.
terraform_version_constraint  = "= ${local.tool_versions.terraform}"
terragrunt_version_constraint = "= ${local.tool_versions.terragrunt}"

locals {
  tool_versions = {
    for line in split("\n", file("${get_repo_root()}/.tool-versions")) :
    split(" ", trimspace(line))[0] => split(" ", trimspace(line))[1]
    if length(regexall("^[a-z]", trimspace(line))) > 0
  }

  aws_region = "us-east-2"

  # Which account a stack is in: the folder directly under live/, described by its account.hcl.
  account = read_terragrunt_config(find_in_parent_folders("account.hcl")).locals

  # On every taggable resource, so anything in the console points back to the code
  # that manages it: the repo, and the Terragrunt stack within it. The repo's name is
  # its old spelling, kept because changing it would retag every resource for no benefit.
  common_tags = {
    Repo      = "amcaughan-personal/personal_infra"
    Stack     = path_relative_to_include() # e.g. live/management/security/cloudtrail
    ManagedBy = "terragrunt"
    Owner     = "amcaughan"
  }
}

remote_state {
  backend = "s3"

  config = {
    # Each account keeps its own state, which only that account can open, so a stack run with the
    # wrong account's sign-in stops here. The key leaves the account's folder out.
    bucket       = local.account.state_bucket
    key          = "aws_infra/live/${trimprefix(path_relative_to_include(), "live/${local.account.account}/")}/terraform.tfstate"
    region       = local.aws_region
    encrypt      = true
    use_lockfile = true
  }
}

generate "provider" {
  path      = "provider.tf"
  if_exists = "overwrite_terragrunt"

  contents = <<EOF
variable "extra_default_tags" {
  type    = map(string)
  default = {}
}

# No profile, so AWS_PROFILE decides (or CI's own credentials).
provider "aws" {
  region = "${local.aws_region}"

  default_tags {
    tags = merge(${jsonencode(local.common_tags)}, var.extra_default_tags)
  }
}
EOF
}

generate "backend_stub" {
  path      = "backend.tf"
  if_exists = "overwrite_terragrunt"

  contents = <<EOF
terraform {
  backend "s3" {}
}
EOF
}
