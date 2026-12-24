# The apply roles of data-simulator-elt's environments, one stack each: apply (production) and
# apply-dev. Each may change only its own environment's resources and state, except that
# production's name patterns also match dev's names. That way round is harmless: production
# applies are the ones that wait for approval.

locals {
  # "" in apply, "-dev" in apply-dev.
  suffix     = trimprefix(basename(get_original_terragrunt_dir()), "apply")
  production = local.suffix == ""

  # Every ELT resource is named data-simulator-elt-* (dev: data-simulator-elt-dev-*); Glue
  # names use underscores.
  prefix      = "data-simulator-elt${local.suffix}"
  glue_prefix = replace(local.prefix, "-", "_")
  arn         = "arn:aws:%s:us-east-2:${get_aws_account_id()}:%s"
}

inputs = {
  repo                = "data-simulator-elt"
  oidc_subject_prefix = "repo:amcaughan-personal@271645414/data-simulator-elt@1179589127"

  resource_prefix      = local.prefix
  environment          = local.production ? null : "dev"
  github_environments  = [local.production ? "infra-production" : "infra-dev"]
  state_write_prefixes = local.production ? ["live/prod/"] : ["live/dev/"]

  manage_statements = [
    {
      sid = "RawZoneBuckets"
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
      sid = "RawZoneCatalog"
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
      sid = "IngestFunctions"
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
      sid = "IngestLogGroups"
      actions = [
        "logs:CreateLogGroup",
        "logs:PutRetentionPolicy",
        "logs:TagResource",
        "logs:UntagResource",
      ]
      resources = [format(local.arn, "logs", "log-group:/aws/lambda/${local.prefix}-*")]
    },
    {
      sid       = "IngestSchedules"
      actions   = ["scheduler:CreateSchedule", "scheduler:UpdateSchedule"]
      resources = [format(local.arn, "scheduler", "schedule/default/${local.prefix}-*")]
    },
    {
      sid       = "IngestAlarms"
      actions   = ["cloudwatch:PutMetricAlarm", "cloudwatch:TagResource", "cloudwatch:UntagResource"]
      resources = [format(local.arn, "cloudwatch", "alarm:${local.prefix}-*")]
    },
  ]

  # The ingest function's role and the scheduler's role need no more than this.
  boundary_statements = [
    {
      sid       = "WriteOwnLogs"
      actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
      resources = [format(local.arn, "logs", "log-group:/aws/lambda/${local.prefix}-*")]
    },
    {
      sid       = "UseRawZone"
      actions   = ["s3:GetObject", "s3:PutObject", "s3:ListBucket"]
      resources = ["arn:aws:s3:::${local.prefix}-*", "arn:aws:s3:::${local.prefix}-*/*"]
    },
    {
      sid       = "InvokeOwnFunctions"
      actions   = ["lambda:InvokeFunction"]
      resources = [format(local.arn, "lambda", "function:${local.prefix}-*")]
    },
  ]

  pass_role_services = ["lambda.amazonaws.com", "scheduler.amazonaws.com"]
}
