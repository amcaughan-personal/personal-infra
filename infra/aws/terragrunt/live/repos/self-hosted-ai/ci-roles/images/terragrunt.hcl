include "root" {
  path = find_in_parent_folders("root.hcl")
}

include "common" {
  path           = find_in_parent_folders("common.hcl")
  merge_strategy = "deep"
}

terraform {
  source = "${get_repo_root()}/infra/aws/terragrunt//modules/github-ci-environment-role"
}

locals {
  repositories = "arn:aws:ecr:us-east-2:${get_aws_account_id()}:repository/self-hosted-ai-*"
}

# Builds the runner image on main and pushes it to this repo's registry.
# Pushing changes nothing that runs: a workflow uses a runner image only once it names the tag.
inputs = {
  repo                = "self-hosted-ai"
  oidc_subject_prefix = "repo:amcaughan-personal@271645414/self-hosted-ai@1481286945"
  github_environment  = "images"
  purpose             = "images"
  description         = "push self-hosted-ai's container images"

  statements = [
    # Signing in to ECR is account-wide; reading and pushing are limited to the registries.
    {
      sid       = "SignInToEcr"
      actions   = ["ecr:GetAuthorizationToken"]
      resources = ["*"]
    },
    {
      sid = "PushImages"
      actions = [
        "ecr:BatchCheckLayerAvailability", "ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer",
        "ecr:InitiateLayerUpload", "ecr:UploadLayerPart", "ecr:CompleteLayerUpload", "ecr:PutImage",
      ]
      resources = [local.repositories]
    },
  ]

  role_arn_name = "IMAGES_ROLE_ARN"
  published_values = {
    REGISTRY = "${get_aws_account_id()}.dkr.ecr.us-east-2.amazonaws.com"
  }
}
