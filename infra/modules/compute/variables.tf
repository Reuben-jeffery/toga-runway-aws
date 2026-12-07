variable "name" {
  description = "Prefix for resource names"
  type        = string
}

variable "instance_type" {
  description = "EC2 instance type (free-tier eligible)"
  type        = string
  default     = "t3.micro"
}

variable "subnet_id" {
  description = "Public subnet for the server"
  type        = string
}

variable "security_group_id" {
  description = "App security group"
  type        = string
}
