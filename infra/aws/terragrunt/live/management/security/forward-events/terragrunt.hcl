include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "${get_repo_root()}/infra/aws/terragrunt/modules/forward-events"
}

# IAM's events all happen in us-east-1; sign-ins and the rest can happen anywhere.
inputs = {
  event_patterns = {
    security-events    = read_terragrunt_config("${get_terragrunt_dir()}/../security-alerts.hcl").locals.forwarded
    guardduty-findings = jsonencode({ source = ["aws.guardduty"], detail-type = ["GuardDuty Finding"] })
  }
}
