variable "event_patterns" {
  description = "EventBridge patterns (JSON) to forward, by name."
  type        = map(string)
}

variable "to_management_account" {
  description = "Send them to the organization's management account instead of this account's own bus."
  type        = bool
  default     = false
}
