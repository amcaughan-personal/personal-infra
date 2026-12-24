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
  # The ELT half's ingest function and the analytics half's dbt runner.
  function_arns = [
    for name in ["ingest", "runner"] :
    "arn:aws:lambda:us-east-2:${get_aws_account_id()}:function:demo-elt-analytics-dev-${name}"
  ]
  repository_arn = "arn:aws:ecr:us-east-2:${get_aws_account_id()}:repository/demo-elt-analytics-runner"
}

# Deploys the ingest code and the dbt runner's image to this environment's functions, then
# runs each once.
inputs = {
  repo                = "demo-elt-analytics"
  oidc_subject_prefix = "repo:amcaughan-personal@271645414/demo-elt-analytics@1510641884"
  github_environment  = "dev"
  purpose             = "deploy"
  description         = "deploy the ingest code and the dbt runner image"

  statements = [
    # Signing in to ECR is account-wide; reading and pushing are limited to the registry.
    {
      sid       = "SignInToEcr"
      actions   = ["ecr:GetAuthorizationToken"]
      resources = ["*"]
    },
    # Lambda checks that whoever points a function at an image can read it.
    {
      sid       = "ReadImages"
      actions   = ["ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer", "ecr:BatchCheckLayerAvailability"]
      resources = [local.repository_arn]
    },
    # The dev job builds the image and pushes it; prod deploys the same image.
    {
      sid       = "PushImages"
      actions   = ["ecr:InitiateLayerUpload", "ecr:UploadLayerPart", "ecr:CompleteLayerUpload", "ecr:PutImage"]
      resources = [local.repository_arn]
    },
    {
      sid       = "UpdateCode"
      actions   = ["lambda:UpdateFunctionCode", "lambda:GetFunction", "lambda:GetFunctionConfiguration"]
      resources = local.function_arns
    },
    # The smoke tests run each function after its deploy.
    {
      sid       = "SmokeTest"
      actions   = ["lambda:InvokeFunction"]
      resources = local.function_arns
    },
  ]

  role_arn_name = "DEPLOY_ROLE_ARN"
}
