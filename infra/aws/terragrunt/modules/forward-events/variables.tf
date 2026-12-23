variable "event_patterns" {
  description = "EventBridge patterns (JSON) to forward from every other region, by name."
  type        = map(string)
}
