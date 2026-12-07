variable "name" {
  description = "Prefix for resource names"
  type        = string
}

variable "instance_class" {
  description = "RDS instance class (free-tier eligible)"
  type        = string
  default     = "db.t4g.micro"
}

variable "subnet_ids" {
  description = "Private subnets for the DB subnet group"
  type        = list(string)
}

variable "security_group_id" {
  description = "Database security group"
  type        = string
}

variable "db_name" {
  description = "Initial database name"
  type        = string
  default     = "toga"
}

variable "username" {
  description = "Master username"
  type        = string
  default     = "toga_admin"
}

variable "password" {
  description = "Master password"
  type        = string
  sensitive   = true
}
