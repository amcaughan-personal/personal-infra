# The AWS organization. It existed before this code, so the first apply imports it.

data "aws_organizations_organization" "existing" {}

import {
  to = aws_organizations_organization.this
  id = data.aws_organizations_organization.existing.id
}

resource "aws_organizations_organization" "this" {
  feature_set                   = "ALL"
  aws_service_access_principals = var.trusted_services
  enabled_policy_types          = var.policy_types

  lifecycle {
    prevent_destroy = true
  }
}
