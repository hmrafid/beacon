resource "aws_cloudwatch_log_group" "beacon" {
  name              = "/beacon/${var.environment}"
  retention_in_days = var.log_retention_days
}
