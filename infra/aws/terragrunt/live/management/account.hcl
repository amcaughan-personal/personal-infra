# The organization's management account: billing, sign-in, guardrails, the audit log and alerts.
locals {
  account      = "management"
  state_bucket = "amcaughan-tf-state-us-east-2"
}
