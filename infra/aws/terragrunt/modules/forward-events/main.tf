# Sends matching events from every other enabled region to this region's event bus, so one set
# of rules here covers the whole account. A region enabled later is included on the next apply.

data "aws_region" "current" {}
data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}
data "aws_regions" "enabled" {}

locals {
  home_bus = "arn:${data.aws_partition.current.partition}:events:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:event-bus/default"

  forwards = merge([
    for region in setsubtract(data.aws_regions.enabled.names, [data.aws_region.current.region]) : {
      for name, pattern in var.event_patterns : "${region}/${name}" => { region = region, name = name, pattern = pattern }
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
  name               = "forward-events-to-${data.aws_region.current.region}"
  description        = "Lets EventBridge in other regions send events to this account's bus here"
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
  name          = "forward-${each.value.name}"
  description   = "Send ${each.value.name} to ${data.aws_region.current.region}, where the alerts are"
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
