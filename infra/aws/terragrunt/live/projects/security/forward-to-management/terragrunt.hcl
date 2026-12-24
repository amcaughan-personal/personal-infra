include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "${get_repo_root()}/infra/aws/terragrunt/modules/forward-events"
}

inputs = {
  to_management_account = true

  # The same events management watches for in its own account.
  event_patterns = {
    security-events    = read_terragrunt_config("${get_repo_root()}/infra/aws/terragrunt/live/management/security/security-alerts.hcl").locals.forwarded
    guardduty-findings = jsonencode({ source = ["aws.guardduty"], detail-type = ["GuardDuty Finding"] })
  }
}
