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
  # The one bucket every site is served from, with a folder per site.
  bucket = "arn:aws:s3:::websites-${get_aws_account_id()}"
}

# Publishes the built sites: copies their files to the bucket and clears CloudFront's copies.
# It can't change the bucket, the distribution or anything else.
inputs = {
  repo                = "websites"
  oidc_subject_prefix = "repo:amcaughan-personal@271645414/websites@1517104254"
  github_environment  = "production"
  purpose             = "deploy"
  description         = "upload the built sites and clear the CDN's cache"

  statements = [
    # aws s3 sync compares what's there with the new build, then uploads and removes files.
    {
      sid       = "CompareFiles"
      actions   = ["s3:ListBucket"]
      resources = [local.bucket]
    },
    {
      sid       = "PublishFiles"
      actions   = ["s3:PutObject", "s3:DeleteObject", "s3:AbortMultipartUpload"]
      resources = ["${local.bucket}/*"]
    },
    # Distributions have only IDs, so this one is scoped by its Repo tag.
    {
      sid       = "ClearCache"
      actions   = ["cloudfront:CreateInvalidation", "cloudfront:GetInvalidation"]
      resources = ["arn:aws:cloudfront::${get_aws_account_id()}:distribution/*"]
      conditions = [
        { test = "StringEquals", variable = "aws:ResourceTag/Repo", values = ["amcaughan-personal/websites"] },
      ]
    },
  ]
}
