# What nobody in the accounts of one organizational unit may do, whatever their own permissions say.
# It protects what tells the management account about trouble, so taking over a project isn't enough
# to hide it. The admin sign-in is exempt, because it manages these things.

data "aws_iam_policy_document" "this" {
  statement {
    sid       = "StayInTheOrganization"
    effect    = "Deny"
    actions   = ["organizations:LeaveOrganization"]
    resources = ["*"]
  }

  statement {
    sid    = "KeepGuardDutyOn"
    effect = "Deny"
    actions = [
      "guardduty:CreateFilter",
      "guardduty:CreateIPSet",
      "guardduty:CreateTrustedEntitySet",
      "guardduty:DeleteDetector",
      "guardduty:UpdateDetector",
      "guardduty:UpdateFilter",
      "guardduty:UpdateIPSet",
      "guardduty:UpdateTrustedEntitySet",
    ]
    resources = ["*"]

    condition {
      test     = "ArnNotLike"
      variable = "aws:PrincipalArn"
      values   = var.exempt_principals
    }
  }

  statement {
    sid    = "KeepForwardingEvents"
    effect = "Deny"
    actions = [
      "events:DeleteRule",
      "events:DisableRule",
      "events:PutRule",
      "events:PutTargets",
      "events:RemoveTargets",
    ]
    resources = ["arn:aws:events:*:*:rule/forward-*"]

    condition {
      test     = "ArnNotLike"
      variable = "aws:PrincipalArn"
      values   = var.exempt_principals
    }
  }

  statement {
    sid    = "KeepTheForwardingRole"
    effect = "Deny"
    actions = [
      "iam:AttachRolePolicy",
      "iam:DeleteRole",
      "iam:DeleteRolePolicy",
      "iam:DetachRolePolicy",
      "iam:PutRolePermissionsBoundary",
      "iam:PutRolePolicy",
      "iam:UpdateAssumeRolePolicy",
    ]
    resources = ["arn:aws:iam::*:role/forward-events-*"]

    condition {
      test     = "ArnNotLike"
      variable = "aws:PrincipalArn"
      values   = var.exempt_principals
    }
  }
}

resource "aws_organizations_policy" "this" {
  name        = var.name
  description = "Keeps security monitoring on, whatever an account's own permissions say"
  type        = "SERVICE_CONTROL_POLICY"
  content     = data.aws_iam_policy_document.this.json
}

resource "aws_organizations_policy_attachment" "this" {
  policy_id = aws_organizations_policy.this.id
  target_id = var.unit_id
}
