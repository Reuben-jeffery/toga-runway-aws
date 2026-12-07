# Generates the DB password and Django secret key and stores them in SSM Parameter Store
# as SecureString (encrypted with the free AWS-managed aws/ssm key).

resource "random_password" "db" {
  length  = 32
  special = false # letters and digits only: safe inside a DATABASE_URL
}

resource "random_password" "django_secret" {
  length  = 50
  special = true
}

resource "aws_ssm_parameter" "db_password" {
  name  = "/${var.name}/db_password"
  type  = "SecureString"
  value = random_password.db.result
}

resource "aws_ssm_parameter" "django_secret_key" {
  name  = "/${var.name}/django_secret_key"
  type  = "SecureString"
  value = random_password.django_secret.result
}
