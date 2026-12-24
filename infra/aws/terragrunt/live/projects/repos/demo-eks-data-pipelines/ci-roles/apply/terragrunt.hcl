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
  # Every demo-eks-data-pipelines resource is named demo-eks-data-pipelines-*; Glue names use underscores.
  prefix = "demo-eks-data-pipelines"
  arn    = "arn:aws:%s:us-east-2:${get_aws_account_id()}:%s"
}

inputs = {
  repo                = "demo-eks-data-pipelines"
  oidc_subject_prefix = "repo:amcaughan-personal@271645414/demo-eks-data-pipelines@1470781659"

  # One environment, like the cluster it runs on. Applies wait for approval.
  github_environments = ["infra-production"]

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
    {
      sid       = "Catalog"
      actions   = ["glue:CreateDatabase", "glue:UpdateDatabase", "glue:CreateTable", "glue:UpdateTable", "glue:TagResource", "glue:UntagResource"]
      resources = [format(local.arn, "glue", "catalog"), format(local.arn, "glue", "database/demo_eks_data_pipelines*"), format(local.arn, "glue", "table/demo_eks_data_pipelines*/*")]
    },
    {
      sid       = "Workgroups"
      actions   = ["athena:CreateWorkGroup", "athena:UpdateWorkGroup", "athena:TagResource", "athena:UntagResource"]
      resources = [format(local.arn, "athena", "workgroup/${local.prefix}*")]
    },
  ]

  # The pod roles (demo-eks-data-pipelines-pod-*) need no more than this: ingest writes raw JSON lines
  # to this repo's buckets; dbt queries in its own workgroups and writes its own databases.
  boundary_statements = [
    # Where the data-simulator API publishes its address.
    {
      sid       = "ReadApiAddress"
      actions   = ["ssm:GetParameter"]
      resources = [format(local.arn, "ssm", "parameter/services/data-simulator-api/*")]
    },
    {
      sid       = "UseOwnBuckets"
      actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:AbortMultipartUpload"]
      resources = ["arn:aws:s3:::${local.prefix}-*/*"]
    },
    {
      sid       = "ListOwnBuckets"
      actions   = ["s3:ListBucket", "s3:GetBucketLocation"]
      resources = ["arn:aws:s3:::${local.prefix}-*"]
    },
    # dbt-athena reads the data catalog's metadata (which catalog, which tables) before queries.
    {
      sid       = "ReadDataCatalog"
      actions   = ["athena:GetDataCatalog", "athena:ListTableMetadata"]
      resources = [format(local.arn, "athena", "datacatalog/AwsDataCatalog")]
    },
    {
      sid       = "QueryInOwnWorkgroups"
      actions   = ["athena:StartQueryExecution", "athena:StopQueryExecution", "athena:GetQueryExecution", "athena:GetQueryResults", "athena:GetWorkGroup"]
      resources = [format(local.arn, "athena", "workgroup/${local.prefix}*")]
    },
    {
      sid = "UseOwnCatalog"
      actions = [
        "glue:GetDatabase", "glue:GetDatabases", "glue:GetTable", "glue:GetTables",
        "glue:GetPartition", "glue:GetPartitions", "glue:BatchGetPartition",
        "glue:CreateTable", "glue:UpdateTable", "glue:DeleteTable", "glue:BatchDeleteTable",
        "glue:GetTableVersions", "glue:DeleteTableVersion", "glue:BatchDeleteTableVersion",
        "glue:CreatePartition", "glue:BatchCreatePartition", "glue:UpdatePartition",
        "glue:DeletePartition", "glue:BatchDeletePartition",
      ]
      resources = [format(local.arn, "glue", "catalog"), format(local.arn, "glue", "database/demo_eks_data_pipelines*"), format(local.arn, "glue", "table/demo_eks_data_pipelines*/*")]
    },
  ]

  # None: eks-platform links the pod roles to their pods (Pod Identity).
  pass_role_services = []
}
