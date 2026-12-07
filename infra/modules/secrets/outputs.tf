output "db_password" {
  value     = random_password.db.result
  sensitive = true
}

output "parameter_names" {
  value = [aws_ssm_parameter.db_password.name, aws_ssm_parameter.django_secret_key.name]
}
