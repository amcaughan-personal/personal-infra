# Lets the GitHub stack, which runs in the management account, read what this account's projects
# publish for their workflows (/github/<repo>/...), and nothing else.

data "aws_partition" "current" {}
data "aws_region" "current" {}
data "aws_caller_identity" "current" {}

data "aws_organizations_organization" "this" {
  return_organization_only = true # all a member account may ask
}

data "aws_iam_policy_document" "assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "AWS"
      identifiers = ["arn:${data.aws_partition.current.partition}:iam::${data.aws_organizations_organization.this.master_account_id}:root"]
    }

    # The GitHub stack is only ever run by hand, with the admin sign-in.
    condition {
      test     = "ArnLike"
      variable = "aws:PrincipalArn"
      values   = ["arn:${data.aws_partition.current.partition}:iam::*:role/aws-reserved/sso.amazonaws.com/*/AWSReservedSSO_AdministratorAccess_*"]
    }
  }
}

resource "aws_iam_role" "this" {
  name               = "github-values-reader"
  description        = "Lets personal-infra's GitHub stack read what projects here publish for their workflows"
  assume_role_policy = data.aws_iam_policy_document.assume.json
}

data "aws_iam_policy_document" "read" {
  statement {
    actions = ["ssm:GetParametersByPath"]
    resources = [
      for path in ["github", "github/*"] :
      "arn:${data.aws_partition.current.partition}:ssm:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:parameter/${path}"
    ]
  }
}

resource "aws_iam_role_policy" "read" {
  name   = "read-published-values"
  role   = aws_iam_role.this.id
  policy = data.aws_iam_policy_document.read.json
}
