# Monitoring: container logs, alarms that email through SNS, a health check and a dashboard.

locals {
  alarm_actions = [aws_sns_topic.alerts.arn]
}

# ---------- Alerts by email ----------

resource "aws_sns_topic" "alerts" {
  name = "${var.name}-alerts"
}

# AWS emails a confirmation link first. Alarms only reach you after you click it.
resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# ---------- Container logs ----------

# Docker's awslogs driver writes the app and Nginx logs here (see deploy/docker-compose.prod.yml).
resource "aws_cloudwatch_log_group" "containers" {
  for_each          = toset(["app", "nginx"])
  name              = "${var.log_group_prefix}/${each.key}"
  retention_in_days = var.log_retention_days
}

# ---------- Health check ----------

# Route 53 calls http://<server>/health/ every 30 seconds from several AWS regions.
resource "aws_route53_health_check" "app" {
  ip_address        = var.server_public_ip
  port              = 80
  type              = "HTTP"
  resource_path     = "/health/"
  request_interval  = 30
  failure_threshold = 3

  tags = { Name = "${var.name}-health" }
}

# ---------- Alarms ----------

resource "aws_cloudwatch_metric_alarm" "cpu_high" {
  alarm_name          = "${var.name}-cpu-high"
  alarm_description   = "App server CPU above ${var.cpu_threshold}% for 5 minutes"
  namespace           = "AWS/EC2"
  metric_name         = "CPUUtilization"
  dimensions          = { InstanceId = var.instance_id }
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanThreshold"
  threshold           = var.cpu_threshold
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions
}

# disk_used_percent comes from the CloudWatch agent on the server (EC2 has no disk metric).
resource "aws_cloudwatch_metric_alarm" "disk_high" {
  alarm_name          = "${var.name}-disk-high"
  alarm_description   = "App server root disk above ${var.disk_threshold}% used"
  namespace           = "CWAgent"
  metric_name         = "disk_used_percent"
  dimensions          = { InstanceId = var.instance_id }
  statistic           = "Maximum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanThreshold"
  threshold           = var.disk_threshold
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions
}

# HealthCheckStatus is 1 when healthy and 0 when failing. Route 53 metrics live in us-east-1.
resource "aws_cloudwatch_metric_alarm" "health_check_failing" {
  alarm_name          = "${var.name}-health-check-failing"
  alarm_description   = "/health/ has been failing for 2 minutes"
  namespace           = "AWS/Route53"
  metric_name         = "HealthCheckStatus"
  dimensions          = { HealthCheckId = aws_route53_health_check.app.id }
  statistic           = "Minimum"
  period              = 60
  evaluation_periods  = 2
  comparison_operator = "LessThanThreshold"
  threshold           = 1
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions
}

resource "aws_cloudwatch_metric_alarm" "db_free_storage_low" {
  alarm_name          = "${var.name}-db-free-storage-low"
  alarm_description   = "RDS free storage below ${floor(var.db_free_storage_threshold_bytes / 1073741824)} GiB"
  namespace           = "AWS/RDS"
  metric_name         = "FreeStorageSpace"
  dimensions          = { DBInstanceIdentifier = var.db_identifier }
  statistic           = "Minimum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "LessThanThreshold"
  threshold           = var.db_free_storage_threshold_bytes
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions
}

# ---------- Dashboard ----------

resource "aws_cloudwatch_dashboard" "main" {
  dashboard_name = var.name

  dashboard_body = jsonencode({
    widgets = [
      {
        type = "alarm", x = 0, y = 0, width = 24, height = 3
        properties = {
          title = "Alarms"
          alarms = [
            aws_cloudwatch_metric_alarm.cpu_high.arn,
            aws_cloudwatch_metric_alarm.disk_high.arn,
            aws_cloudwatch_metric_alarm.health_check_failing.arn,
            aws_cloudwatch_metric_alarm.db_free_storage_low.arn,
          ]
        }
      },
      {
        type = "metric", x = 0, y = 3, width = 8, height = 6
        properties = {
          title  = "Server CPU %"
          region = var.aws_region
          view   = "timeSeries"
          stat   = "Average"
          period = 300
          metrics = [
            ["AWS/EC2", "CPUUtilization", "InstanceId", var.instance_id],
          ]
          yAxis = { left = { min = 0, max = 100 } }
          annotations = {
            horizontal = [{ label = "Alarm", value = var.cpu_threshold }]
          }
        }
      },
      {
        type = "metric", x = 8, y = 3, width = 8, height = 6
        properties = {
          title  = "Server memory and disk used %"
          region = var.aws_region
          view   = "timeSeries"
          stat   = "Average"
          period = 60
          metrics = [
            ["CWAgent", "mem_used_percent", "InstanceId", var.instance_id, { label = "Memory" }],
            ["CWAgent", "disk_used_percent", "InstanceId", var.instance_id, { label = "Disk /" }],
          ]
          yAxis = { left = { min = 0, max = 100 } }
          annotations = {
            horizontal = [{ label = "Disk alarm", value = var.disk_threshold }]
          }
        }
      },
      {
        type = "metric", x = 16, y = 3, width = 8, height = 6
        properties = {
          title  = "Health check (1 = healthy)"
          region = var.aws_region
          view   = "timeSeries"
          stat   = "Minimum"
          period = 60
          metrics = [
            ["AWS/Route53", "HealthCheckStatus", "HealthCheckId", aws_route53_health_check.app.id],
          ]
          yAxis = { left = { min = 0, max = 1 } }
        }
      },
      {
        type = "metric", x = 0, y = 9, width = 8, height = 6
        properties = {
          title  = "Database CPU %"
          region = var.aws_region
          view   = "timeSeries"
          stat   = "Average"
          period = 300
          metrics = [
            ["AWS/RDS", "CPUUtilization", "DBInstanceIdentifier", var.db_identifier],
          ]
          yAxis = { left = { min = 0, max = 100 } }
        }
      },
      {
        type = "metric", x = 8, y = 9, width = 8, height = 6
        properties = {
          title  = "Database free storage (bytes)"
          region = var.aws_region
          view   = "timeSeries"
          stat   = "Minimum"
          period = 300
          metrics = [
            ["AWS/RDS", "FreeStorageSpace", "DBInstanceIdentifier", var.db_identifier],
          ]
          annotations = {
            horizontal = [{ label = "Alarm", value = var.db_free_storage_threshold_bytes }]
          }
        }
      },
      {
        type = "metric", x = 16, y = 9, width = 8, height = 6
        properties = {
          title  = "Database connections"
          region = var.aws_region
          view   = "timeSeries"
          stat   = "Maximum"
          period = 300
          metrics = [
            ["AWS/RDS", "DatabaseConnections", "DBInstanceIdentifier", var.db_identifier],
          ]
        }
      },
      {
        type = "log", x = 0, y = 15, width = 24, height = 6
        properties = {
          title  = "Latest Nginx requests"
          region = var.aws_region
          view   = "table"
          query  = "SOURCE '${aws_cloudwatch_log_group.containers["nginx"].name}' | fields @timestamp, @message | sort @timestamp desc | limit 50"
        }
      },
    ]
  })
}
