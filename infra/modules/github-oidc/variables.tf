variable "name" {
  description = "Prefix for resource names"
  type        = string
}

variable "github_repo" {
  description = "GitHub repo allowed to deploy, as owner/name"
  type        = string
}

variable "ecr_repository_arn" {
  description = "ECR repository the pipeline pushes to"
  type        = string
}

variable "instance_id" {
  description = "EC2 instance the pipeline deploys to"
  type        = string
}
