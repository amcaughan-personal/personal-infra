# Sends matching events from every enabled region to one event bus in this region, so one set of
# rules there covers them all. By default that's this account's own bus. With to_management_account
# it's the organization's management account's, whose bus must accept them (see event-bus-access).
# A region enabled later is included on the next apply.

data "aws_region" "current" {}
data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}
data "aws_regions" "enabled" {}

data "aws_organizations_organization" "this" {
  count                    = var.to_management_account ? 1 : 0
  return_organization_only = true # all a member account may ask
}

locals {
  home_region  = data.aws_region.current.region
  home_account = var.to_management_account ? data.aws_organizations_organization.this[0].master_account_id : data.aws_caller_identity.current.account_id
  home_bus     = "arn:${data.aws_partition.current.partition}:events:${local.home_region}:${local.home_account}:event-bus/default"

  # An account may have both kinds, so their names differ.
  role_name   = var.to_management_account ? "forward-events-to-management" : "forward-events-to-${local.home_region}"
  rule_prefix = var.to_management_account ? "forward-to-management" : "forward"

  # The home region's own events already reach this account's bus there.
  regions = var.to_management_account ? data.aws_regions.enabled.names : setsubtract(data.aws_regions.enabled.names, [local.home_region])

  forwards = merge([
    for region in local.regions : {
      for name, pattern in var.event_patterns : "${region}/${name}" => {
        region = region
        name   = name
        # In the home region, only events that happened there: other regions' may also arrive on
        # its bus, and those regions send their own.
        pattern = region == local.home_region ? jsonencode(merge(jsondecode(pattern), { region = [region] })) : pattern
      }
    }
  ]...)
}

data "aws_iam_policy_document" "assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_iam_role" "forward" {
  name               = local.role_name
  description        = var.to_management_account ? "Lets EventBridge send events to the management account's bus" : "Lets EventBridge in other regions send events to this account's bus here"
  assume_role_policy = data.aws_iam_policy_document.assume.json
}

data "aws_iam_policy_document" "forward" {
  statement {
    actions   = ["events:PutEvents"]
    resources = [local.home_bus]
  }
}

resource "aws_iam_role_policy" "forward" {
  name   = "put-events"
  role   = aws_iam_role.forward.id
  policy = data.aws_iam_policy_document.forward.json
}

resource "aws_cloudwatch_event_rule" "forward" {
  for_each = local.forwards

  region        = each.value.region
  name          = "${local.rule_prefix}-${each.value.name}"
  description   = "Send ${each.value.name} to ${var.to_management_account ? "the management account" : local.home_region}, where the alerts are"
  event_pattern = each.value.pattern
}

resource "aws_cloudwatch_event_target" "home" {
  for_each = local.forwards

  region    = each.value.region
  rule      = aws_cloudwatch_event_rule.forward[each.key].name
  target_id = "HomeRegion"
  arn       = local.home_bus
  role_arn  = aws_iam_role.forward.arn
}
