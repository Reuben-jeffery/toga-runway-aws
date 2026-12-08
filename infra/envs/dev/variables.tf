variable "aws_region" {
  description = "AWS region for the dev environment"
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Project name, used in tags and resource names"
  type        = string
  default     = "toga-runway-aws"
}

variable "owner" {
  description = "Who owns these resources"
  type        = string
  default     = "theophilus"
}

variable "environment" {
  description = "Environment name"
  type        = string
  default     = "dev"
}

variable "github_repo" {
  description = "GitHub repo whose main branch may deploy, as in its OIDC token subject (immutable format: owner@id/repo@id)"
  type        = string
  default     = "Reuben-jeffery@193407947/toga-runway-aws@1485123877"
}

variable "alert_email" {
  description = "Email address for alarm emails. Set it in terraform.tfvars (gitignored), never in code"
  type        = string
}
