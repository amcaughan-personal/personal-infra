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
  source = "${get_repo_root()}/infra/aws/terragrunt/modules/guardduty-crypto-autokill"
}

inputs = {
  sns_topic_arn  = dependency.alerts_sns.outputs.topic_arn
  function_name  = "guardduty-crypto-autokill"
  stop_instances = true

  # Not reserved: a new account's Lambda limit is too low to set any aside.
  reserved_concurrent_executions = -1

  # The cluster's spot nodes: Kubernetes replaces them, and nothing on their disks matters.
  terminate_repo_tags = ["amcaughan-personal/eks-platform"]

  finding_type_prefixes = [
    "CryptoCurrency:EC2/"
  ]
}
