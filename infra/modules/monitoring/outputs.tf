output "sns_topic_arn" {
  value = aws_sns_topic.alerts.arn
}

output "log_group_names" {
  value = [for g in aws_cloudwatch_log_group.containers : g.name]
}

output "dashboard_url" {
  value = "https://${var.aws_region}.console.aws.amazon.com/cloudwatch/home?region=${var.aws_region}#dashboards/dashboard/${aws_cloudwatch_dashboard.main.dashboard_name}"
}
