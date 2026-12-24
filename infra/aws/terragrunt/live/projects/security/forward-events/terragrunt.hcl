include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "${get_repo_root()}/infra/aws/terragrunt/modules/forward-events"
}

# To this account's own bus, for the miner response. Everything goes to the management account too,
# which sends the emails (see forward-to-management).
inputs = {
  event_patterns = {
    guardduty-findings = jsonencode({ source = ["aws.guardduty"], detail-type = ["GuardDuty Finding"] })
  }
}
