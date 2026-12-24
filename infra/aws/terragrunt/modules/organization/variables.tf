variable "trusted_services" {
  description = "AWS services that may work across the organization's accounts. Leaving one out turns it off."
  type        = set(string)

  validation {
    condition     = contains(var.trusted_services, "sso.amazonaws.com")
    error_message = "Keep sso.amazonaws.com: sign-in to every account (IAM Identity Center) depends on it."
  }
}

variable "policy_types" {
  description = "Policy types the organization can use, e.g. SERVICE_CONTROL_POLICY."
  type        = set(string)
  default     = []
}
