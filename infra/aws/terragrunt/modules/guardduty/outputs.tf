output "detector_ids" {
  description = "Detector ID by region."
  value       = { for region, detector in aws_guardduty_detector.this : region => detector.id }
}
