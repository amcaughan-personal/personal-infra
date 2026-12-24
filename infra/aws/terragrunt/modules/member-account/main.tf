# One member account, in an organizational unit of its own so guardrails can be put on the unit.
#
# Creating an account is hard to undo: a closed one lingers for 90 days, and its email address can't
# be used for another. So Terraform refuses to delete it, and removing this code wouldn't close it.

data "aws_organizations_organization" "this" {}

data "aws_ssm_parameter" "email" {
  name = var.email_param_name
}

resource "aws_organizations_organizational_unit" "this" {
  name      = var.unit_name
  parent_id = one(data.aws_organizations_organization.this.roots).id
}

resource "aws_organizations_account" "this" {
  name      = var.name
  email     = trimspace(nonsensitive(data.aws_ssm_parameter.email.value))
  parent_id = aws_organizations_organizational_unit.this.id

  close_on_deletion = false

  lifecycle {
    prevent_destroy = true
  }
}
