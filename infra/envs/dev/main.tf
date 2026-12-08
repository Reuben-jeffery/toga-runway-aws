# The dev environment: wires the modules together.

locals {
  name = "${var.project}-${var.environment}"
}

module "network" {
  source = "../../modules/network"
  name   = local.name
}

module "ecr" {
  source = "../../modules/ecr"
  name   = var.project
}

module "compute" {
  source            = "../../modules/compute"
  name              = local.name
  subnet_id         = module.network.public_subnet_ids[0]
  security_group_id = module.network.app_sg_id
}

module "secrets" {
  source = "../../modules/secrets"
  name   = "${var.project}/${var.environment}"
}

module "database" {
  source            = "../../modules/database"
  name              = local.name
  subnet_ids        = module.network.private_subnet_ids
  security_group_id = module.network.db_sg_id
  password          = module.secrets.db_password
}

module "github_oidc" {
  source             = "../../modules/github-oidc"
  name               = local.name
  github_repo        = var.github_repo
  ecr_repository_arn = module.ecr.repository_arn
  instance_id        = module.compute.instance_id
}

module "monitoring" {
  source           = "../../modules/monitoring"
  name             = local.name
  log_group_prefix = "/${var.project}/${var.environment}"
  aws_region       = var.aws_region
  alert_email      = var.alert_email
  instance_id      = module.compute.instance_id
  server_public_ip = module.compute.public_ip
  db_identifier    = module.database.identifier
}
