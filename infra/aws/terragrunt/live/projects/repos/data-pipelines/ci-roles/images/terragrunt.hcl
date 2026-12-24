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
  repositories = "arn:aws:ecr:us-east-2:${get_aws_account_id()}:repository/data-pipelines-*"
}

# Builds data-pipelines' images (ingest, dbt) on main and pushes them to its registries.
# Pushing changes nothing that runs: a pipeline uses an image only once its DAG names the tag.
inputs = {
  repo                = "data-pipelines"
  oidc_subject_prefix = "repo:amcaughan-personal@271645414/data-pipelines@1470781659"
  github_environment  = "images"
  purpose             = "images"
  description         = "push data-pipelines' container images"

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
