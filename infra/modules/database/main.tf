# PostgreSQL on RDS in the private subnets. Not reachable from the internet.

resource "aws_db_subnet_group" "this" {
  name       = "${var.name}-db-subnets"
  subnet_ids = var.subnet_ids
}

resource "aws_db_instance" "this" {
  identifier     = "${var.name}-db"
  engine         = "postgres"
  engine_version = "16"
  instance_class = var.instance_class

  allocated_storage = 20
  storage_type      = "gp2"
  storage_encrypted = true

  db_name  = var.db_name
  username = var.username
  password = var.password

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [var.security_group_id]
  publicly_accessible    = false
  multi_az               = false

  # Automated daily backups, kept 1 day (the free plan's limit).
  backup_retention_period = 1
  backup_window           = "03:00-04:00"

  # Dev settings so terraform destroy removes it cleanly.
  skip_final_snapshot = true
  deletion_protection = false
  apply_immediately   = true
}
