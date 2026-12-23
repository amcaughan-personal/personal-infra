# An apply role for one repo, or for one of its environments (var.environment) when it has
# several, used by Terragrunt applies from its main branch. It reads what
# the plan role reads (the github-ci-read-access module), writes the repo's Terraform state,
# and may create and change, but never delete, the resources named in var.manage_statements.
# Destroys and anything outside those stay local applies.
#
# IAM roles are the way out of any such limit, so the repo's own roles are handled
# separately: it may create and change roles named <prefix>-* only with this repo's
# permissions boundary attached, which caps what those roles can do at var.boundary_statements.
# It can't touch the boundary itself, or any github-ci-* role or policy, and it can't assume
# another role: the repo's roles may read and delete data, which this one may not.

data "aws_partition" "current" {}
data "aws_caller_identity" "current" {}

locals {
  partition     = data.aws_partition.current.partition
  account_id    = data.aws_caller_identity.current.account_id
  provider_host = trimprefix(var.provider_url, "https://")
  state_bucket  = "arn:${local.partition}:s3:::${var.state_bucket}"
  prefix        = coalesce(var.resource_prefix, var.repo)

  # Production's role, and the only role of a repo with one environment, has no suffix.
  name          = var.environment == null ? var.repo : "${var.repo}-${var.environment}"
  arn_parameter = var.environment == null ? "APPLY_ROLE_ARN" : "APPLY_ROLE_ARN_${upper(var.environment)}"
  own_roles     = "arn:${local.partition}:iam::${local.account_id}:role/${local.prefix}-*"
  ci_identity = [
    "arn:${local.partition}:iam::${local.account_id}:role/github-ci-*",
    "arn:${local.partition}:iam::${local.account_id}:policy/github-ci-*",
  ]
}

module "read_access" {
  source = "../github-ci-read-access"

  repo                       = var.repo
  state_bucket               = var.state_bucket
  shared_ssm_parameter_paths = var.shared_ssm_parameter_paths
}

# --------------------------------------------------------------------------------------
# Permissions boundary for the repo's roles
# --------------------------------------------------------------------------------------

data "aws_iam_policy_document" "boundary" {
  dynamic "statement" {
    for_each = var.boundary_statements
    content {
      sid       = statement.value.sid
      actions   = statement.value.actions
      resources = statement.value.resources

      dynamic "condition" {
        for_each = statement.value.conditions
        content {
          test     = condition.value.test
          variable = condition.value.variable
          values   = condition.value.values
        }
      }
    }
  }
}

resource "aws_iam_policy" "boundary" {
  name        = "github-ci-boundary-${local.name}"
  description = "The most any IAM role created by ${local.name}'s CI applies may do"
  policy      = data.aws_iam_policy_document.boundary.json
}

# --------------------------------------------------------------------------------------
# Role
# --------------------------------------------------------------------------------------

data "aws_iam_policy_document" "apply_assume" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.provider_host}:aud"
      values   = ["sts.amazonaws.com"]
    }

    # Only jobs in these GitHub environments, which allow only the main branch.
    condition {
      test     = "StringEquals"
      variable = "${local.provider_host}:sub"
      values   = [for env in var.github_environments : "${var.oidc_subject_prefix}:environment:${env}"]
    }
  }
}

resource "aws_iam_role" "apply" {
  name                 = "github-ci-apply-${local.name}"
  description          = "Terragrunt applies from ${var.repo}'s main branch${var.environment == null ? "" : ", ${var.environment} only"}"
  assume_role_policy   = data.aws_iam_policy_document.apply_assume.json
  max_session_duration = 3600
}

resource "aws_iam_role_policy_attachment" "apply_read_only" {
  role       = aws_iam_role.apply.name
  policy_arn = module.read_access.managed_policy_arns[0]
}

resource "aws_iam_role_policy" "apply_deny_data_reads" {
  name   = "deny_data_reads"
  role   = aws_iam_role.apply.id
  policy = module.read_access.deny_data_reads_json
}

resource "aws_iam_role_policy" "apply_plan_reads" {
  name   = "plan_reads"
  role   = aws_iam_role.apply.id
  policy = module.read_access.plan_reads_json
}

data "aws_iam_policy_document" "apply_state" {
  statement {
    sid       = "ListOwnState"
    actions   = ["s3:ListBucket"]
    resources = [local.state_bucket]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["${var.repo}/*"]
    }
  }

  # All of the repo's state, since an apply can also preview the next environment's plan.
  statement {
    sid       = "ReadOwnState"
    actions   = ["s3:GetObject"]
    resources = ["${local.state_bucket}/${var.repo}/*"]
  }

  statement {
    sid       = "WriteOwnState"
    actions   = ["s3:PutObject"]
    resources = [for prefix in var.state_write_prefixes : "${local.state_bucket}/${var.repo}/${prefix}*"]
  }

  statement {
    sid       = "UnlockOwnState"
    actions   = ["s3:DeleteObject"]
    resources = [for prefix in var.state_write_prefixes : "${local.state_bucket}/${var.repo}/${prefix}*.tflock"]
  }
}

resource "aws_iam_role_policy" "apply_state" {
  name   = "terraform_state"
  role   = aws_iam_role.apply.id
  policy = data.aws_iam_policy_document.apply_state.json
}

# Create and change the repo's own resources.
data "aws_iam_policy_document" "apply_resources" {
  dynamic "statement" {
    for_each = var.manage_statements
    content {
      sid       = statement.value.sid
      actions   = statement.value.actions
      resources = statement.value.resources

      dynamic "condition" {
        for_each = statement.value.conditions
        content {
          test     = condition.value.test
          variable = condition.value.variable
          values   = condition.value.values
        }
      }
    }
  }

  statement {
    sid = "CreateOwnRolesWithBoundary"
    actions = [
      "iam:CreateRole",
      "iam:PutRolePolicy",
      "iam:PutRolePermissionsBoundary",
    ]
    resources = [local.own_roles]

    condition {
      test     = "StringEquals"
      variable = "iam:PermissionsBoundary"
      values   = [aws_iam_policy.boundary.arn]
    }
  }

  # These actions don't support the boundary condition, but can't grant permissions. Changing
  # who can assume an existing role (iam:UpdateAssumeRolePolicy) isn't among them: that stays
  # a local apply.
  statement {
    sid = "ChangeOwnRoles"
    actions = [
      "iam:UpdateRole",
      "iam:UpdateRoleDescription",
      "iam:TagRole",
      "iam:UntagRole",
    ]
    resources = [local.own_roles]
  }

  # Only to the services listed; none for a repo whose roles are linked to their users
  # elsewhere (e.g. data-pipelines' pod roles, by eks-platform).
  dynamic "statement" {
    for_each = length(var.pass_role_services) > 0 ? [1] : []
    content {
      sid       = "PassOwnRoles"
      actions   = ["iam:PassRole"]
      resources = [local.own_roles]

      condition {
        test     = "StringEquals"
        variable = "iam:PassedToService"
        values   = var.pass_role_services
      }
    }
  }
}

resource "aws_iam_role_policy" "apply_resources" {
  name   = "manage_resources"
  role   = aws_iam_role.apply.id
  policy = data.aws_iam_policy_document.apply_resources.json
}

# Explicit denies, so no allow added later can undo them.
data "aws_iam_policy_document" "apply_guardrails" {
  statement {
    sid    = "DenyCiIdentityChanges"
    effect = "Deny"
    actions = [
      "iam:Attach*",
      "iam:Create*",
      "iam:Delete*",
      "iam:Detach*",
      "iam:PassRole",
      "iam:Put*",
      "iam:SetDefaultPolicyVersion",
      "iam:Tag*",
      "iam:Untag*",
      "iam:Update*",
    ]
    resources = local.ci_identity
  }

  statement {
    sid       = "DenyBoundaryRemoval"
    effect    = "Deny"
    actions   = ["iam:DeleteRolePermissionsBoundary"]
    resources = ["*"]
  }

  # A role in the same account can be assumed by whoever its trust policy names, with no
  # permission of their own, and CI writes the trust policy of the roles it creates.
  statement {
    sid       = "DenyAssumingRoles"
    effect    = "Deny"
    actions   = ["sts:AssumeRole"]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "apply_guardrails" {
  name   = "guardrails"
  role   = aws_iam_role.apply.id
  policy = data.aws_iam_policy_document.apply_guardrails.json
}

# personal-infra's GitHub stack turns this into the repo's Actions secret of the same name
# (a secret because it contains the account ID, so GitHub masks it in public logs).
resource "aws_ssm_parameter" "apply_role_arn" {
  #checkov:skip=CKV2_AWS_34:Not a secret: a role ARN, kept out of public logs by GitHub's secret masking
  name        = "/github/${var.repo}/${local.arn_parameter}"
  description = "Terragrunt apply role for ${var.repo}'s main branch${var.environment == null ? "" : ", ${var.environment} only"}"
  type        = "String"
  value       = aws_iam_role.apply.arn
}
