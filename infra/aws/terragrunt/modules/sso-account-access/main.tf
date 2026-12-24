# Lets the one person who signs in use existing permission sets in a member account. The sets are
# looked up by name: AdministratorAccess was made by hand when Identity Center was set up.

data "aws_organizations_organization" "this" {}

data "aws_ssoadmin_instances" "this" {}

locals {
  instance_arn      = one(data.aws_ssoadmin_instances.this.arns)
  identity_store_id = one(data.aws_ssoadmin_instances.this.identity_store_ids)
  account_id        = one([for a in data.aws_organizations_organization.this.accounts : a.id if a.name == var.account_name])
}

data "aws_identitystore_users" "all" {
  identity_store_id = local.identity_store_id
}

data "aws_ssoadmin_permission_set" "this" {
  for_each = var.permission_sets

  instance_arn = local.instance_arn
  name         = each.key
}

resource "aws_ssoadmin_account_assignment" "this" {
  for_each = data.aws_ssoadmin_permission_set.this

  instance_arn       = local.instance_arn
  permission_set_arn = each.value.arn

  principal_type = "USER"
  principal_id   = one(data.aws_identitystore_users.all.users).user_id # fails if there's ever a second user

  target_type = "AWS_ACCOUNT"
  target_id   = local.account_id

  lifecycle {
    precondition {
      condition     = local.account_id != null
      error_message = "The organization has no account named ${var.account_name}."
    }
  }
}
