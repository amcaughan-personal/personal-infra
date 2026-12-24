variable "repo" {
  description = "Repo name in the amcaughan-personal org. Also its Terraform state prefix and its /github/<repo>/ SSM path."
  type        = string
}

variable "oidc_subject_prefix" {
  description = "The repo part of GitHub's OIDC subject claim: `gh api repos/<org>/<repo>/actions/oidc/customization/sub` shows it as sub_claim_prefix."
  type        = string
}

variable "oidc_provider_arn" {
  type = string
}

variable "provider_url" {
  type    = string
  default = "https://token.actions.githubusercontent.com"
}

variable "state_bucket" {
  description = "Terraform state bucket. The repo's state lives under the <repo>/ prefix."
  type        = string
}

variable "shared_ssm_parameter_paths" {
  description = "SSM parameter paths the plan may read besides the repo's own, e.g. \"/services/*\"."
  type        = list(string)
  default     = []
}

variable "public_ecr_pull" {
  description = "Let plans sign in to public ECR (e.g. to fetch Helm charts from public.ecr.aws without being throttled as an anonymous puller)."
  type        = bool
  default     = false
}

variable "state_prefix" {
  description = "Where the repo's state lives in the bucket, if not under its name."
  type        = string
  default     = null
}

variable "role_arn_name" {
  description = "What to publish the role's ARN as, for a repo with a plan role in more than one account."
  type        = string
  default     = "PLAN_ROLE_ARN"
}
