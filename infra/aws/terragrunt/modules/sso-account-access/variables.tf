variable "account_name" {
  description = "The member account's name in the organization."
  type        = string
}

variable "permission_sets" {
  description = "Names of the permission sets to use there."
  type        = set(string)
}
