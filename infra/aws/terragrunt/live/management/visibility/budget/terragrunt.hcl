include "root" {
  path = find_in_parent_folders("root.hcl")
}

dependency "visibility_alerts_sns" {
  config_path = "../alerts-sns"

  mock_outputs = {
    topic_arn = "arn:aws:sns:us-east-2:000000000000:visibility-alerts"
  }

  mock_outputs_allowed_terraform_commands = ["init", "plan", "validate", "destroy"]
}

terraform {
  source = "${get_repo_root()}/infra/aws/terragrunt/modules/budget"
}

inputs = {
  budget_name  = "Monthly Spend"
  limit_amount = "50.0"
  limit_unit   = "USD"
  time_unit    = "MONTHLY"
  budget_type  = "COST"

  billing_view_name = "primary"

  email_param_name = "/infra/alert_email"
  sns_topic_arn    = dependency.visibility_alerts_sns.outputs.topic_arn

  notifications = [
    { notification_type = "ACTUAL", threshold = 20.0 }, # $10: well above an idle month
    { notification_type = "ACTUAL", threshold = 60.0 },
    { notification_type = "ACTUAL", threshold = 100.0 },
    { notification_type = "FORECASTED", threshold = 100.0 },
  ]
}
