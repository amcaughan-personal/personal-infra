variable "sns_topic_arn" {
  type = string
}

variable "alerts" {
  description = <<-EOT
    What to email about. Each entry is one rule: the key names it, title heads the email, and
    pattern is the EventBridge event pattern that triggers it, as JSON.
  EOT
  type = map(object({
    title   = string
    pattern = string
  }))
}
