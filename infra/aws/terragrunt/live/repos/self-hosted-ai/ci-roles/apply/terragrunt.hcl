include "root" {
  path = find_in_parent_folders("root.hcl")
}

include "common" {
  path           = find_in_parent_folders("common.hcl")
  merge_strategy = "deep"
}

# The double slash copies all of modules/, which the role module's read-access module needs.
terraform {
  source = "${get_repo_root()}/infra/aws/terragrunt//modules/github-ci-apply-role"
}

locals {
  # Every self-hosted-ai resource is named self-hosted-ai-*.
  prefix = "self-hosted-ai"
  arn    = "arn:aws:%s:us-east-2:${get_aws_account_id()}:%s"
}

inputs = {
  repo                = "self-hosted-ai"
  oidc_subject_prefix = "repo:amcaughan-personal@271645414/self-hosted-ai@1481286945"

  # One environment, like the cluster it runs on. Applies wait for approval.
  github_environments = ["infra-production"]

  # The platform's own resources: the runner's image registry, and (with self-hosted models)
  # the bucket that caches model weights.
  manage_statements = [
    {
      sid       = "ImageRegistries"
      actions   = ["ecr:CreateRepository", "ecr:PutLifecyclePolicy", "ecr:PutImageTagMutability", "ecr:PutImageScanningConfiguration", "ecr:TagResource", "ecr:UntagResource"]
      resources = [format(local.arn, "ecr", "repository/${local.prefix}-*")]
    },
    {
      sid       = "Buckets"
      actions   = ["s3:CreateBucket", "s3:PutBucketPolicy", "s3:PutBucketPublicAccessBlock", "s3:PutBucketTagging", "s3:PutEncryptionConfiguration", "s3:PutLifecycleConfiguration"]
      resources = ["arn:aws:s3:::${local.prefix}-*"]
    },
  ]

  # The platform creates no roles of its own: tasks run as their workflow's pod role. Should it
  # ever need one, it may only read its own buckets.
  boundary_statements = [
    {
      sid       = "ReadOwnBuckets"
      actions   = ["s3:GetObject", "s3:ListBucket", "s3:GetBucketLocation"]
      resources = ["arn:aws:s3:::${local.prefix}-*", "arn:aws:s3:::${local.prefix}-*/*"]
    },
  ]

  pass_role_services = []
}
