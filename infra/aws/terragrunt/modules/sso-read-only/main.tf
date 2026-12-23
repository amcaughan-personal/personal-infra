# Read-only access to the account through Identity Center, for everyday looking around and for
# coding agents. It reads configuration and data, but not stored secrets.
#
# Secrets are kept out by one rule instead of a list: this access can't decrypt. Anything stored
# encrypted with KMS, such as an SSM SecureString or a Secrets Manager secret, is unreadable
# from the day it's created. So a secret goes in one of those, never in a plain String parameter.
# The exceptions are secrets Terraform generates: they're in its state and in the environment
# variables of the function that uses them, and plans need to read both.

data "aws_ssoadmin_instances" "this" {}
data "aws_caller_identity" "current" {}

locals {
  instance_arn      = one(data.aws_ssoadmin_instances.this.arns)
  identity_store_id = one(data.aws_ssoadmin_instances.this.identity_store_ids)
}

# One person, one user. A second one would fail here, to decide who gets this.
data "aws_identitystore_users" "all" {
  identity_store_id = local.identity_store_id
}

resource "aws_ssoadmin_permission_set" "this" {
  name             = var.name
  description      = "Read everything except stored secrets, change nothing"
  instance_arn     = local.instance_arn
  session_duration = "PT8H"
}

resource "aws_ssoadmin_managed_policy_attachment" "read_only" {
  instance_arn       = local.instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.this.arn
  managed_policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

data "aws_iam_policy_document" "no_secrets" {
  # Lambda decrypts a function's environment variables for whoever reads the function.
  statement {
    sid       = "DenyDecryptExceptLambda"
    effect    = "Deny"
    actions   = ["kms:Decrypt"]
    resources = ["*"]

    condition {
      test     = "StringNotLike"
      variable = "kms:ViaService"
      values   = ["lambda.*.amazonaws.com"]
    }
  }

  statement {
    sid       = "ReadLambdaEnvironment"
    actions   = ["kms:Decrypt"]
    resources = ["*"]

    condition {
      test     = "StringLike"
      variable = "kms:ViaService"
      values   = ["lambda.*.amazonaws.com"]
    }
  }
}

resource "aws_ssoadmin_permission_set_inline_policy" "no_secrets" {
  instance_arn       = local.instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.this.arn
  inline_policy      = data.aws_iam_policy_document.no_secrets.json
}

resource "aws_ssoadmin_account_assignment" "this" {
  instance_arn       = local.instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.this.arn

  principal_type = "USER"
  principal_id   = one(data.aws_identitystore_users.all.users).user_id

  target_type = "AWS_ACCOUNT"
  target_id   = data.aws_caller_identity.current.account_id

  # Assigning is what creates the role in the account, so have its policies ready.
  depends_on = [
    aws_ssoadmin_managed_policy_attachment.read_only,
    aws_ssoadmin_permission_set_inline_policy.no_secrets,
  ]
}
