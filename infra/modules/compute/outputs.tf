output "instance_id" {
  value = aws_instance.app.id
}

output "public_ip" {
  value = aws_instance.app.public_ip
}

output "cloudwatch_agent_config_parameter" {
  value = aws_ssm_parameter.cloudwatch_agent.name
}
