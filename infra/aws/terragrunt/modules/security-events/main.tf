# Emails about API calls and sign-ins that are rare here and matter when they happen, saying who
# did what, from where. The events come from CloudTrail through EventBridge, which only delivers
# them in the region they happened in: the forward-events module brings other regions' here.

locals {
  # EventBridge wants one quoted string per line, with <placeholders> left unescaped (see
  # guardduty-eventbridge).
  message = {
    for name, alert in var.alerts : name => join("\n", [
      for line in [
        alert.title,
        "",
        "What:  <event> (<service>)",
        "Who:   <who>",
        "Where: account <account>, <region>, from <ip> using <agent>",
        "When:  <time>",
        "Error: <error> (blank if it succeeded)",
        "",
        "If this wasn't you, look the event up: https://<region>.console.aws.amazon.com/cloudtrailv2/home?region=<region>#/events/<id>",
      ] : replace(replace(jsonencode(line), "\\u003c", "<"), "\\u003e", ">")
    ])
  }
}

resource "aws_cloudwatch_event_rule" "this" {
  for_each = var.alerts

  name          = "security-${each.key}"
  description   = each.value.title
  event_pattern = each.value.pattern
}

resource "aws_cloudwatch_event_target" "email" {
  for_each = var.alerts

  rule      = aws_cloudwatch_event_rule.this[each.key].name
  target_id = "SendToSNS"
  arn       = var.sns_topic_arn

  input_transformer {
    input_paths = {
      event   = "$.detail.eventName"
      service = "$.detail.eventSource"
      who     = "$.detail.userIdentity.arn"
      account = "$.account"
      region  = "$.detail.awsRegion"
      ip      = "$.detail.sourceIPAddress"
      agent   = "$.detail.userAgent"
      time    = "$.detail.eventTime"
      error   = "$.detail.errorCode"
      id      = "$.detail.eventID"
    }
    input_template = local.message[each.key]
  }
}
