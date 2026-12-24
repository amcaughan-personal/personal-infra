# The apply roles of demo-elt-analytics's environments, one stack each: apply (production) and
# apply-dev. Each may change only its own environment's resources and state, except that
# production's name patterns also match dev's names. That way round is harmless: production
# applies are the ones that wait for approval.

locals {
  # "" in apply, "-dev" in apply-dev.
  suffix     = trimprefix(basename(get_original_terragrunt_dir()), "apply")
  production = local.suffix == ""

  # Every resource, ELT and analytics, is named demo-elt-analytics-* (dev: -dev-*); Glue names
  # use underscores.
  prefix      = "demo-elt-analytics${local.suffix}"
  glue_prefix = replace(local.prefix, "-", "_")
  arn         = "arn:aws:%s:us-east-2:${get_aws_account_id()}:%s"

  # The image registry is shared (live/shared), and applied with dev.
  registry_statements = [for statement in [
    {
      sid = "RunnerRegistry"
      actions = [
        "ecr:CreateRepository",
        "ecr:PutLifecyclePolicy",
        "ecr:PutImageTagMutability",
        "ecr:PutImageScanningConfiguration",
        "ecr:TagResource",
        "ecr:UntagResource",
      ]
      resources = [format(local.arn, "ecr", "repository/demo-elt-analytics-*")]
    },
  ] : statement if !local.production]
}

inputs = {
  repo                = "demo-elt-analytics"
  oidc_subject_prefix = "repo:amcaughan-personal@271645414/demo-elt-analytics@1510641884"

  resource_prefix      = local.prefix
  environment          = local.production ? null : "dev"
  github_environments  = [local.production ? "infra-production" : "infra-dev"]
  state_write_prefixes = local.production ? ["live/prod/"] : ["live/dev/", "live/shared/"]

  # Creating the dbt runner's function stays a local apply: Lambda needs its creator to read the
  # image from ECR, which CI roles can't (image contents count as data).
  manage_statements = concat(local.registry_statements, [
    {
      sid = "Buckets"
      actions = [
        "s3:CreateBucket",
        "s3:PutBucketPolicy",
        "s3:PutBucketPublicAccessBlock",
        "s3:PutBucketTagging",
        "s3:PutEncryptionConfiguration",
        "s3:PutLifecycleConfiguration",
      ]
      resources = ["arn:aws:s3:::${local.prefix}-*"]
    },
    {
      sid = "Catalog"
      actions = [
        "glue:CreateDatabase",
        "glue:UpdateDatabase",
        "glue:CreateTable",
        "glue:UpdateTable",
        "glue:TagResource",
        "glue:UntagResource",
      ]
      resources = [
        format(local.arn, "glue", "catalog"),
        format(local.arn, "glue", "database/${local.glue_prefix}*"),
        format(local.arn, "glue", "table/${local.glue_prefix}*/*"),
      ]
    },
    {
      sid = "Workgroups"
      actions = [
        "athena:CreateWorkGroup",
        "athena:UpdateWorkGroup",
        "athena:TagResource",
        "athena:UntagResource",
      ]
      resources = [format(local.arn, "athena", "workgroup/${local.prefix}*")]
    },
    {
      sid = "Functions"
      actions = [
        "lambda:CreateFunction",
        "lambda:UpdateFunctionConfiguration",
        "lambda:PutFunctionConcurrency",
        "lambda:PutFunctionEventInvokeConfig",
        "lambda:UpdateFunctionEventInvokeConfig",
        "lambda:TagResource",
        "lambda:UntagResource",
      ]
      resources = [format(local.arn, "lambda", "function:${local.prefix}-*")]
    },
    {
      sid = "LogGroups"
      actions = [
        "logs:CreateLogGroup",
        "logs:PutRetentionPolicy",
        "logs:TagResource",
        "logs:UntagResource",
      ]
      resources = [format(local.arn, "logs", "log-group:/aws/lambda/${local.prefix}-*")]
    },
    {
      sid       = "Schedules"
      actions   = ["scheduler:CreateSchedule", "scheduler:UpdateSchedule"]
      resources = [format(local.arn, "scheduler", "schedule/default/${local.prefix}-*")]
    },
    {
      sid       = "Alarms"
      actions   = ["cloudwatch:PutMetricAlarm", "cloudwatch:TagResource", "cloudwatch:UntagResource"]
      resources = [format(local.arn, "cloudwatch", "alarm:${local.prefix}-*")]
    },
  ])

  # The functions' and schedulers' roles need no more than this: write the raw zone, and run dbt
  # in the environment's own workgroup, reading and writing its own tables.
  boundary_statements = [
    {
      sid       = "WriteOwnLogs"
      actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
      resources = [format(local.arn, "logs", "log-group:/aws/lambda/${local.prefix}-*")]
    },
    {
      sid = "QueryInOwnWorkgroups"
      actions = [
        "athena:StartQueryExecution",
        "athena:StopQueryExecution",
        "athena:GetQueryExecution",
        "athena:GetQueryResults",
        "athena:GetWorkGroup",
      ]
      resources = [format(local.arn, "athena", "workgroup/${local.prefix}*")]
    },
    {
      sid = "ReadCatalog"
      actions = [
        "glue:GetDatabase",
        "glue:GetDatabases",
        "glue:GetTable",
        "glue:GetTables",
        "glue:GetPartition",
        "glue:GetPartitions",
        "glue:BatchGetPartition",
      ]
      resources = [
        format(local.arn, "glue", "catalog"),
        format(local.arn, "glue", "database/*"),
        format(local.arn, "glue", "table/${local.glue_prefix}*/*"),
      ]
    },
    {
      sid = "WriteOwnTables"
      actions = [
        "glue:CreateTable",
        "glue:UpdateTable",
        "glue:DeleteTable",
        "glue:BatchDeleteTable",
        "glue:GetTableVersions",
        "glue:DeleteTableVersion",
        "glue:BatchDeleteTableVersion",
        "glue:CreatePartition",
        "glue:BatchCreatePartition",
        "glue:UpdatePartition",
        "glue:DeletePartition",
        "glue:BatchDeletePartition",
      ]
      resources = [
        format(local.arn, "glue", "catalog"),
        format(local.arn, "glue", "database/${local.glue_prefix}*"),
        format(local.arn, "glue", "table/${local.glue_prefix}*/*"),
      ]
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
    {
      sid       = "InvokeOwnFunctions"
      actions   = ["lambda:InvokeFunction"]
      resources = [format(local.arn, "lambda", "function:${local.prefix}-*")]
    },
  ]

  pass_role_services = ["lambda.amazonaws.com", "scheduler.amazonaws.com"]
}
