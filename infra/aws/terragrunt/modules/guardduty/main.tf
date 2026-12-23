# GuardDuty in every enabled region: stolen credentials get used where nobody is looking. It's
# billed by what it analyses, so regions with nothing in them cost next to nothing. A region
# enabled later is included on the next apply. Findings elsewhere reach the alerts here through
# the forward-events stack.

data "aws_regions" "enabled" {}

resource "aws_guardduty_detector" "this" {
  for_each = data.aws_regions.enabled.names

  region = each.key
  enable = var.enable
}

resource "aws_guardduty_detector_feature" "s3_data_events" {
  for_each = aws_guardduty_detector.this

  region      = each.key
  detector_id = each.value.id
  name        = "S3_DATA_EVENTS"
  status      = var.enable_s3_logs ? "ENABLED" : "DISABLED"
}

# From when it ran only in us-east-2.
moved {
  from = aws_guardduty_detector.this
  to   = aws_guardduty_detector.this["us-east-2"]
}

moved {
  from = aws_guardduty_detector_feature.s3_data_events
  to   = aws_guardduty_detector_feature.s3_data_events["us-east-2"]
}
