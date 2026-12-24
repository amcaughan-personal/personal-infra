variable "name" {
  type = string
}

variable "unit_id" {
  description = "The organizational unit whose accounts it applies to."
  type        = string
}

variable "exempt_principals" {
  description = "Role ARN patterns that may still change security monitoring."
  type        = list(string)
}
