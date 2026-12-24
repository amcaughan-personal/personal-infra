include "root" {
  path = find_in_parent_folders("root.hcl")
}

dependency "alerts_sns" {
  config_path = "../alerts-sns"

  mock_outputs = {
    topic_arn = "arn:aws:sns:us-east-2:000000000000:security-alerts"
  }

  mock_outputs_allowed_terraform_commands = ["init", "plan", "validate", "destroy"]
}

terraform {
  source = "${get_repo_root()}/infra/aws/terragrunt/modules/security-events"
}

inputs = {
  sns_topic_arn = dependency.alerts_sns.outputs.topic_arn
  alerts        = read_terragrunt_config("${get_terragrunt_dir()}/../security-alerts.hcl").locals.alerts
}
