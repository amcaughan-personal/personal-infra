include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "${get_repo_root()}/infra/aws/terragrunt/modules/alerts-sns"
}

inputs = {
  topic_name       = "security-alerts"
  email_param_name = "/infra/alert_email"

  publisher_statements = [
    # Projects' alarms, which find this topic by its name
    {
      sid                   = "AllowCloudWatchAlarmsPublish"
      principal_type        = "Service"
      principal_identifiers = ["cloudwatch.amazonaws.com"]
      actions               = ["sns:Publish"]
    },

    # EventBridge rules in this account
    {
      sid                   = "AllowEventBridgePublish"
      principal_type        = "Service"
      principal_identifiers = ["events.amazonaws.com"]
      actions               = ["sns:Publish"]
    },
  ]
}
