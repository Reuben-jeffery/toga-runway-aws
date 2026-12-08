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
  description = "GitHub repo (owner/name) whose main branch may deploy"
  type        = string
  default     = "Reuben-jeffery/toga-runway-aws"
}
