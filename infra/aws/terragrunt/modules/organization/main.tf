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

# New member accounts get no root password, and nobody can recover one. The rare task that needs
# root is done from this account, in a session limited to that task. This account's own root user
# isn't affected.
resource "aws_iam_organizations_features" "root_access" {
  enabled_features = ["RootCredentialsManagement", "RootSessions"]

  depends_on = [aws_organizations_organization.this] # which trusts iam.amazonaws.com
}
