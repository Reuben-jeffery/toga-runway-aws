variable "name" {
  description = "Prefix for resource names"
  type        = string
}

variable "log_group_prefix" {
  description = "Prefix for the CloudWatch log groups, e.g. /toga-runway-aws/dev"
  type        = string
}

variable "aws_region" {
  description = "Region the dashboard reads metrics from"
  type        = string
}

variable "alert_email" {
  description = "Email address that receives alarm emails through SNS"
  type        = string
}

variable "instance_id" {
  description = "EC2 app server to watch"
  type        = string
}

variable "server_public_ip" {
  description = "Public IP the health check calls"
  type        = string
}

variable "db_identifier" {
  description = "RDS instance identifier to watch"
  type        = string
}

variable "log_retention_days" {
  description = "How long CloudWatch Logs keeps container logs"
  type        = number
  default     = 14
}

variable "cpu_threshold" {
  description = "Server CPU percent that raises the CPU alarm"
  type        = number
  default     = 80
}

variable "disk_threshold" {
  description = "Root disk used percent that raises the disk alarm"
  type        = number
  default     = 80
}

variable "db_free_storage_threshold_bytes" {
  description = "RDS free storage below this raises the alarm (2 GiB of the 20 GiB disk)"
  type        = number
  default     = 2147483648
}
