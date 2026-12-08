output "server_public_ip" {
  value = module.compute.public_ip
}

output "server_instance_id" {
  value = module.compute.instance_id
}

output "ecr_repository_url" {
  value = module.ecr.repository_url
}

output "db_endpoint" {
  value = module.database.endpoint
}

output "ssm_parameter_names" {
  value = module.secrets.parameter_names
}

output "github_deploy_role_arn" {
  value = module.github_oidc.role_arn
}

output "dashboard_url" {
  value = module.monitoring.dashboard_url
}

output "log_group_names" {
  value = module.monitoring.log_group_names
}

output "cloudwatch_agent_config_parameter" {
  value = module.compute.cloudwatch_agent_config_parameter
}
