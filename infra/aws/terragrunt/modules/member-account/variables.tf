variable "name" {
  description = "The account's name, which other stacks look it up by."
  type        = string
}

variable "unit_name" {
  description = "The organizational unit to create for it."
  type        = string
}

variable "email_param_name" {
  description = "SSM parameter with the account's email address, which no other AWS account may use."
  type        = string
}
